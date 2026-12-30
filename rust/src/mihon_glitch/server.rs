use super::*;
use mihon_apk_runtime::LocalServer;
use std::{
    net::{Ipv4Addr, Shutdown, SocketAddr, TcpListener, TcpStream},
    sync::mpsc,
};

pub(super) const KEY: &str = "x-glitch-token";
const SERVERS: usize = 8;
const CONNECTIONS: usize = 32;
const HEAD: usize = 64 << 10;

type Job = (Vec<u8>, mpsc::Sender<Vec<u8>>);

static OPEN: Mutex<Vec<Arc<Running>>> = Mutex::new(Vec::new());

struct Running {
    port: u16,
    secret: String,
    stop: AtomicBool,
    peers: Mutex<HashMap<SocketAddr, TcpStream>>,
}

impl Running {
    fn enter(&self, from: SocketAddr, peer: &TcpStream) -> bool {
        let mut peers = self.peers.lock();
        let room = !self.stop.load(Ordering::Relaxed) && peers.len() < CONNECTIONS;
        let copy = room.then(|| peer.try_clone().ok()).flatten();
        copy.map(|copy| peers.insert(from, copy)).is_some()
    }
    fn close(&self) {
        self.stop.store(true, Ordering::Relaxed);
        for (_, peer) in self.peers.lock().drain() {
            let _ = peer.shutdown(Shutdown::Both);
        }
        let _ = TcpStream::connect((Ipv4Addr::LOCALHOST, self.port));
    }
}

pub(super) struct Door {
    listener: TcpListener,
    pub(super) port: u16,
    secret: String,
}

impl Door {
    pub(super) fn open() -> Result<Self> {
        let mut secret = [0; 16];
        rustls::crypto::aws_lc_rs::default_provider()
            .secure_random
            .fill(&mut secret)
            .map_err(|_| anyhow::anyhow!("no random bytes"))?;
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))?;
        Ok(Self {
            port: listener.local_addr()?.port(),
            listener,
            secret: secret.iter().map(|b| format!("{b:02x}")).collect(),
        })
    }
    pub(super) fn owns(&self, url: &url::Url) -> bool {
        url.scheme() == "http"
            && matches!(url.host_str(), Some("127.0.0.1" | "localhost"))
            && url.port() == Some(self.port)
            && url.username().is_empty()
            && url.password().is_none()
    }
    pub(super) fn hand_out(&self, videos: &mut Value) -> bool {
        let own = |address: &Value| {
            let url = url::Url::parse(address.as_str()?.trim()).ok()?;
            self.owns(&url).then_some(url)
        };
        let mut any = false;
        for video in videos.as_array_mut().into_iter().flatten() {
            if own(&video[address_key(video)]).is_some() {
                any = true;
                add_header(video, KEY, &self.secret);
            }
            for key in ["subtitleTracks", "audioTracks"] {
                for track in video[key].as_array_mut().into_iter().flatten() {
                    if let Some(mut url) = own(&track["url"]) {
                        any = true;
                        url.set_path(&format!("/{}{}", self.secret, url.path()));
                        track["url"] = url.as_str().into();
                    }
                }
            }
        }
        any
    }
    pub(super) fn serve(self, mut server: LocalServer, req: Value) -> Result<()> {
        let port = self.port;
        self.run(move |asked, stop| {
            let web = PublicWeb::for_request(&req);
            for (request, answer) in asked {
                if let Ok(reply) = server.serve(port, request, stop, &web) {
                    let _ = answer.send(reply);
                }
            }
        })
    }
    fn run(
        self,
        work: impl FnOnce(mpsc::Receiver<Job>, &AtomicBool) + Send + 'static,
    ) -> Result<()> {
        let running = Arc::new(Running {
            port: self.port,
            secret: self.secret,
            stop: Default::default(),
            peers: Default::default(),
        });
        let (ask, asked) = mpsc::channel();
        let own = running.clone();
        std::thread::Builder::new()
            .stack_size(8 << 20)
            .spawn(move || work(asked, &own.stop))?;
        let own = running.clone();
        std::thread::Builder::new().spawn(move || listen(self.listener, &own, &ask))?;
        let mut open = OPEN.lock();
        open.push(running);
        let oldest = (open.len() > SERVERS).then(|| open.remove(0));
        drop(open);
        if let Some(oldest) = oldest {
            oldest.close();
        }
        Ok(())
    }
}

fn listen(listener: TcpListener, running: &Arc<Running>, ask: &mpsc::Sender<Job>) {
    let mut listener = Some(listener);
    while !running.stop.load(Ordering::Relaxed) {
        match listener.as_ref().map(TcpListener::accept) {
            Some(Ok((peer, from))) => {
                if !running.enter(from, &peer) {
                    continue;
                }
                let (own, ask) = (running.clone(), ask.clone());
                let started = std::thread::Builder::new().spawn(move || {
                    let _ = answer(peer, &own, &ask);
                    own.peers.lock().remove(&from);
                });
                if started.is_err() {
                    running.peers.lock().remove(&from);
                }
            }
            _ => {
                drop(listener.take());
                std::thread::sleep(Duration::from_millis(200));
                listener = TcpListener::bind((Ipv4Addr::LOCALHOST, running.port)).ok();
            }
        }
    }
}

pub(super) fn address_key(video: &Value) -> &'static str {
    let named = video["videoUrl"].as_str().map(str::trim);
    if named.is_some_and(|text| !text.is_empty() && text != "null") {
        "videoUrl"
    } else {
        "url"
    }
}

pub(super) fn add_header(video: &mut Value, key: &str, value: &str) {
    if !video["headers"]["namesAndValues$okhttp"].is_array() {
        video["headers"] = json!({"namesAndValues$okhttp":[]});
    }
    if let Some(pairs) = video["headers"]["namesAndValues$okhttp"].as_array_mut() {
        let named = |name: &Value| name.as_str().is_some_and(|n| n.eq_ignore_ascii_case(key));
        if !pairs.iter().step_by(2).any(named) {
            pairs.extend([key.into(), value.into()]);
        }
    }
}

fn admitted(head: &str, secret: &str) -> Option<String> {
    let mut lines = head.split("\r\n");
    let mut first = lines.next()?.splitn(3, ' ');
    let verb = first
        .next()
        .filter(|verb| matches!(*verb, "GET" | "HEAD"))?;
    let path = first.next()?;
    let inner = path
        .strip_prefix('/')
        .and_then(|path| path.strip_prefix(secret))
        .filter(|path| path.starts_with('/'));
    let mut known = inner.is_some();
    let mut out = format!("{verb} {} HTTP/1.1\r\n", inner.unwrap_or(path));
    for (name, value) in lines.filter_map(|line| line.split_once(':')) {
        let lower = name.trim().to_ascii_lowercase();
        if lower == KEY {
            known |= value.trim() == secret;
        } else if !matches!(
            &*lower,
            "connection" | "accept-encoding" | "content-length" | "transfer-encoding"
        ) {
            out.push_str(&format!("{lower}: {}\r\n", value.trim()));
        }
    }
    known.then(|| out + "connection: close\r\n\r\n")
}

fn answer(mut peer: TcpStream, running: &Running, ask: &mpsc::Sender<Job>) -> Result<()> {
    peer.set_read_timeout(Some(Duration::from_secs(10)))?;
    let mut head = vec![];
    let end = loop {
        if let Some(end) = head.windows(4).position(|w| w == b"\r\n\r\n") {
            break end;
        }
        let mut part = [0; 4096];
        let size = peer.read(&mut part)?;
        ensure!(size != 0 && head.len() < HEAD, "request head");
        head.extend_from_slice(&part[..size]);
    };
    let refuse = |status: &str| {
        format!("HTTP/1.1 {status}\r\ncontent-length: 0\r\nconnection: close\r\n\r\n").into_bytes()
    };
    let reply = match admitted(std::str::from_utf8(&head[..end])?, &running.secret) {
        Some(request) => {
            let mut open = OPEN.lock();
            if let Some(at) = open.iter().position(|own| std::ptr::eq(&**own, running)) {
                let used = open.remove(at);
                open.push(used);
            }
            drop(open);
            let (send, reply) = mpsc::channel();
            ask.send((request.into_bytes(), send))?;
            reply.recv().unwrap_or_else(|_| refuse("502 Bad Gateway"))
        }
        None => refuse("403 Forbidden"),
    };
    peer.write_all(&reply)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ask(port: u16, head: &str) -> Result<String> {
        let mut peer = TcpStream::connect((Ipv4Addr::LOCALHOST, port))?;
        peer.write_all(head.as_bytes())?;
        let mut reply = String::new();
        peer.read_to_string(&mut reply)?;
        Ok(reply)
    }

    #[test]
    fn a_video_of_the_package_server_plays_only_with_its_key() -> Result<()> {
        let req = json!({"baseUrl":"https://example.org","method":"getVideoList","userAgent":"Browser/1"});
        let web = PublicWeb::for_request(&req);
        let port = web.listen().context("port")?;
        assert!(web.listen().is_none());
        let mut videos = json!([
            {"videoUrl":format!("http://127.0.0.1:{port}/v?url=a"),"headers":null,
                "subtitleTracks":[{"url":format!("http://127.0.0.1:{port}/s.vtt?url=b")}]},
            {"videoUrl":"https://cdn.example.net/a.mp4",
                "headers":{"namesAndValues$okhttp":["User-Agent","Own/1"]}},
            {"videoUrl":format!("http://127.0.0.1:{}/v", port ^ 1)},
            {"videoUrl":format!("https://127.0.0.1:{port}/v")}
        ]);
        web.filter_media(&mut videos);
        let door = web.door.take().context("door")?;
        let secret = door.secret.clone();
        assert!(door.hand_out(&mut videos));
        assert_eq!(videos.as_array().map(Vec::len), Some(2), "{videos}");
        assert_eq!(
            videos[0]["headers"]["namesAndValues$okhttp"],
            json!(["user-agent", "Browser/1", KEY, secret])
        );
        assert_eq!(
            videos[1]["headers"]["namesAndValues$okhttp"],
            json!(["User-Agent", "Own/1"])
        );
        let track = format!("http://127.0.0.1:{port}/{secret}/s.vtt?url=b");
        assert_eq!(videos[0]["subtitleTracks"][0]["url"], json!(track));

        door.run(|asked, _| {
            for (request, answer) in asked {
                if !request.starts_with(b"GET /broken") {
                    let _ = answer.send(request);
                }
            }
        })?;
        let keyed = format!(
            "GET /v?url=a HTTP/1.1\r\nRange: bytes=0-\r\nAccept-Encoding: gzip\r\n{KEY}: {secret}\r\n\r\n"
        );
        let clean = "GET /v?url=a HTTP/1.1\r\nrange: bytes=0-\r\nconnection: close\r\n\r\n";
        let _idle = TcpStream::connect((Ipv4Addr::LOCALHOST, port))?;
        assert_eq!(ask(port, &keyed)?, clean);
        let inner = ask(port, &format!("GET /{secret}/s.vtt?url=b HTTP/1.1\r\n\r\n"))?;
        assert!(inner.starts_with("GET /s.vtt?url=b HTTP/1.1"), "{inner}");
        for head in [
            "GET /v HTTP/1.1\r\n\r\n".to_owned(),
            format!("GET /v HTTP/1.1\r\n{KEY}: 0\r\n\r\n"),
            format!("GET /{secret} HTTP/1.1\r\n\r\n"),
            keyed.replace("GET", "POST"),
        ] {
            assert!(ask(port, &head)?.starts_with("HTTP/1.1 403"), "{head}");
        }
        assert!(ask(port, &keyed.replace("/v", "/broken"))?.starts_with("HTTP/1.1 502"));

        Ok(())
    }

    #[test]
    fn a_dropped_server_lets_go_of_a_player_that_stopped_reading() -> Result<()> {
        let door = Door::open()?;
        let (port, secret) = (door.port, door.secret.clone());
        let (sent, handled) = mpsc::channel();
        let (done, finished) = mpsc::channel();
        door.run(move |asked, _| {
            for (_, answer) in asked {
                let _ = answer.send(vec![0; 32 << 20]);
                let _ = sent.send(());
            }
            let _ = done.send(());
        })?;
        let running = OPEN.lock().iter().find(|own| own.port == port).cloned();
        let running = running.context("server")?;
        let mut stuck = TcpStream::connect((Ipv4Addr::LOCALHOST, port))?;
        stuck.write_all(format!("GET / HTTP/1.1\r\n{KEY}: {secret}\r\n\r\n").as_bytes())?;
        handled.recv_timeout(Duration::from_secs(5))?;
        let _silent = TcpStream::connect((Ipv4Addr::LOCALHOST, port))?;
        std::thread::sleep(Duration::from_millis(100));
        assert_eq!(running.peers.lock().len(), 2);

        for _ in 0..SERVERS {
            Door::open()?.run(|_, _| ())?;
        }
        finished.recv_timeout(Duration::from_secs(2))?;
        assert!(running.peers.lock().is_empty());
        assert!(TcpStream::connect((Ipv4Addr::LOCALHOST, port)).is_err());
        Ok(())
    }

    #[test]
    fn only_a_video_list_of_a_public_source_opens_a_port() {
        for req in [
            json!({"baseUrl":"https://example.org","method":"getEpisodeList"}),
            json!({"method":"getVideoList","episodeData":{"url":"https://example.org/a"}}),
        ] {
            assert!(PublicWeb::for_request(&req).listen().is_none(), "{req}");
        }
    }
}
