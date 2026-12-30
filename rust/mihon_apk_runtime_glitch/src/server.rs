//! A server a call left listening, kept apart from the session so that it answers while the session works.
use crate::{dex::Program, vm::threads::Thread, vm::V, Headers, Host, Response, Vm};
use anyhow::{ensure, Context, Result};
use serde_json::Value;
use std::{
    collections::HashMap,
    sync::{atomic::AtomicBool, Arc},
};

pub struct LocalServer {
    dex: Arc<Program>,
    prefs: Vec<Value>,
    kept: Kept,
}
#[derive(Default)]
struct Kept {
    store: crate::store::Store,
    files: crate::store::Files,
    heap: Vec<crate::Object>,
    serial: crate::heap::Serial,
    statics: HashMap<Arc<str>, V>,
    class_tokens: HashMap<Arc<str>, V>,
    cache: HashMap<String, V>,
    threads: Vec<Thread>,
}
impl Kept {
    fn take(vm: &mut Vm) -> Result<Self> {
        vm.compact()?;
        Ok(Self {
            store: std::mem::take(&mut vm.store),
            files: std::mem::take(&mut vm.files),
            heap: std::mem::take(&mut vm.heap),
            serial: std::mem::take(&mut vm.serial),
            statics: std::mem::take(&mut vm.statics),
            class_tokens: std::mem::take(&mut vm.class_tokens),
            cache: std::mem::take(&mut vm.cache),
            threads: std::mem::take(&mut vm.threads),
        })
    }
}

impl LocalServer {
    pub(crate) fn new(dex: &Arc<Program>, vm: &mut Vm) -> Result<Self> {
        Ok(Self {
            dex: dex.clone(),
            prefs: vm.prefs.to_vec(),
            kept: Kept::take(vm)?,
        })
    }
    #[cfg(test)]
    pub(crate) fn objects(&self) -> usize {
        self.kept.heap.len()
    }
    /// Answers one whole HTTP request with the bytes the package's server on this port wrote.
    pub fn serve(
        &mut self,
        port: u16,
        request: Vec<u8>,
        cancel: &AtomicBool,
        host: &dyn Host,
    ) -> Result<Vec<u8>> {
        // A failed answer costs the threads it ran, so the ones before it are kept.
        let threads = self.kept.threads.clone();
        let kept = std::mem::take(&mut self.kept);
        let mut vm = Vm {
            prefs: &self.prefs,
            host: Some(host),
            store: kept.store,
            files: kept.files,
            heap: kept.heap,
            serial: kept.serial,
            statics: kept.statics,
            class_tokens: kept.class_tokens,
            cache: kept.cache,
            threads: kept.threads,
            ..Vm::idle(&self.dex, cancel, 150000)
        };
        let reply = vm.isolate_dom().and_then(|_| vm.serve(port, request));
        if reply.is_err() {
            vm.threads = threads;
        }
        self.kept = Kept::take(&mut vm)?;
        reply
    }
}

/// Reads an answer that ended with its connection.
pub(crate) fn parse_reply(raw: &[u8]) -> Result<Response> {
    let end = raw.windows(4).position(|w| w == b"\r\n\r\n");
    let end = end.context("virtual HTTP head")?;
    let head = std::str::from_utf8(&raw[..end])?;
    let mut lines = head.split("\r\n");
    let status = lines.next().and_then(|line| line.split(' ').nth(1));
    let status = status.context("virtual HTTP status")?.parse()?;
    let headers: Headers = lines
        .filter_map(|line| line.split_once(':'))
        .map(|(key, value)| (key.trim().to_ascii_lowercase(), value.trim().to_owned()))
        .collect();
    let mut rest = &raw[end + 4..];
    let mut body = vec![];
    if headers.get("transfer-encoding").map(String::as_str) == Some("chunked") {
        loop {
            let line = rest.windows(2).position(|w| w == b"\r\n");
            let line = line.context("virtual HTTP chunk")?;
            let size = std::str::from_utf8(&rest[..line])?.split(';').next();
            let size = usize::from_str_radix(size.unwrap_or_default().trim(), 16)?;
            if size == 0 {
                break;
            }
            let from = line + 2;
            let part = from.checked_add(size).and_then(|to| rest.get(from..to));
            body.extend_from_slice(part.context("virtual HTTP chunk")?);
            rest = rest.get(from + size + 2..).context("virtual HTTP chunk")?;
        }
    } else {
        body = rest.to_vec();
        if let Some(size) = headers.get("content-length") {
            ensure!(body.len() == size.parse::<usize>()?, "virtual HTTP length");
        }
    }
    Ok(Response {
        status,
        headers,
        body,
    })
}
