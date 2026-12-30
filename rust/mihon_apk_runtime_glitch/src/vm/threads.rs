//! Guest threads that wait for a connection, and the servers they leave behind.
use super::*;

/// Unwinds a guest thread to where it started. No guest handler sees it.
#[derive(Debug)]
pub(super) struct Parked;
impl std::fmt::Display for Parked {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        f.write_str("virtual accept would block outside a guest thread")
    }
}
impl std::error::Error for Parked {}

#[derive(Clone)]
pub(crate) struct Frame {
    unit: usize,
    member: Member,
    /// The invoke this frame waits in.
    at: usize,
    regs: Vec<V>,
    depth: usize,
}
/// A thread that waits in `accept`, innermost frame first.
#[derive(Clone)]
pub(crate) struct Thread {
    object: V,
    frames: Vec<Frame>,
}

impl Vm<'_> {
    pub(super) fn park(&mut self) -> anyhow::Error {
        self.parked.clear();
        Parked.into()
    }
    pub(super) fn park_frame(
        &mut self,
        unit: &Dex,
        m: &Member,
        at: usize,
        regs: Vec<V>,
        depth: usize,
    ) {
        if let Some(unit) = self.dex.units.iter().position(|u| std::ptr::eq(u, unit)) {
            self.parked.push(Frame {
                unit,
                member: m.clone(),
                at,
                regs,
                depth,
            });
        }
    }
    fn keep(&mut self, object: V) -> Result<()> {
        let frames = std::mem::take(&mut self.parked);
        // A platform call between two frames holds state of its own, which is gone.
        let whole = frames.iter().rev().enumerate().all(|(i, f)| f.depth == i);
        ensure!(whole && !frames.is_empty(), Parked);
        ensure!(self.threads.len() < 16, "guest thread limit");
        self.set(&object, ":parked", N(1))?;
        self.pin();
        self.threads.push(Thread { object, frames });
        Ok(())
    }
    /// Runs a thread until it ends or waits for a connection. What it throws ends that thread alone.
    pub(super) fn start_thread(&mut self, object: &V, work: &V) -> Result<()> {
        match self.call(work, "run", &[]) {
            Err(e) if e.is::<Parked>() => self.keep(object.clone()),
            Err(e) => self.caught(e).map(drop),
            Ok(_) => Ok(()),
        }
    }
    fn wake(&mut self, thread: Thread) -> Result<()> {
        let dex = self.dex;
        let mut outcome = None;
        let mut frames = thread.frames.into_iter();
        while let Some(f) = frames.next() {
            let unit = dex.units.get(f.unit).context("thread frame")?;
            let result = self.frame(unit, &f.member, f.regs, f.at, outcome.take(), f.depth);
            if matches!(&result, Err(e) if e.is::<Parked>()) {
                self.parked.extend(frames);
                return self.keep(thread.object);
            }
            outcome = Some(result);
        }
        self.set(&thread.object, ":parked", N(0))?;
        match outcome {
            Some(Err(e)) => self.caught(e).map(drop),
            _ => Ok(()),
        }
    }
    pub(crate) fn listens(&self, port: u16) -> bool {
        self.cache.contains_key(&format!(":socket:{port}"))
    }
    pub(crate) fn listening(&self) -> bool {
        !self.threads.is_empty() && self.cache.keys().any(|k| k.starts_with(":socket:"))
    }
    /// Hands one whole request to the guest server on this port and returns all it wrote.
    pub(crate) fn serve(&mut self, port: u16, request: Vec<u8>) -> Result<Vec<u8>> {
        let listener = self
            .cache
            .get(&format!(":socket:{port}"))
            .cloned()
            .context("virtual connection refused")?;
        let peer = self.alloc("Ljava/net/Socket;")?;
        let input = self.stream("Ljava/io/InputStream;", request)?;
        let output = self.stream("Ljava/io/OutputStream;", vec![])?;
        self.set(&peer, ":input", input)?;
        self.set(&peer, ":output", output.clone())?;
        self.pin();
        self.edit(&listener)?.items.push(peer);
        for thread in std::mem::take(&mut self.threads) {
            if let Err(e) = self.wake(thread) {
                // Whoever asked is gone, so nobody is left waiting to be accepted.
                self.edit(&listener)?.items.clear();
                return Err(e);
            }
        }
        let reply = self.read_all(&output, 0)?;
        ensure!(
            !reply.is_empty(),
            GuestException::Raised("Ljava/io/IOException;", "virtual connection reset")
        );
        Ok(reply)
    }
    /// Drops every object that nothing a server keeps can reach.
    pub(crate) fn compact(&mut self) -> Result<()> {
        let waiting = self
            .threads
            .iter()
            .flat_map(|t| std::iter::once(&t.object).chain(t.frames.iter().flat_map(|f| &f.regs)));
        let held = self
            .cache
            .values()
            .chain(self.statics.values())
            .chain(self.class_tokens.values())
            .chain(waiting)
            .cloned()
            .collect();
        self.heap.push(Object {
            items: held,
            ..Default::default()
        });
        let mut root = R(self.heap.len() - 1);
        self.gc.clean = 0;
        self.reclaim(0, &mut root);
        let mut held = std::mem::take(&mut self.heap[root.index()?].items).into_iter();
        let waiting = self.threads.iter_mut().flat_map(|t| {
            std::iter::once(&mut t.object).chain(t.frames.iter_mut().flat_map(|f| &mut f.regs))
        });
        for slot in self
            .cache
            .values_mut()
            .chain(self.statics.values_mut())
            .chain(self.class_tokens.values_mut())
            .chain(waiting)
        {
            *slot = held.next().context("server root")?;
        }
        Ok(())
    }
}
