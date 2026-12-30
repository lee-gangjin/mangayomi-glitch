use super::*;

impl Vm<'_> {
    fn socket_open(&self, socket: &V) -> Result<()> {
        ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
        ensure!(
            self.nullable(socket, ":closed")? != N(1),
            "virtual socket closed"
        );
        Ok(())
    }

    fn socket_bind(&mut self, socket: &V, host: &str, port: i64) -> Result<()> {
        self.socket_open(socket)?;
        ensure!(
            matches!(host, "localhost" | "127.0.0.1" | "::1" | ""),
            "virtual sockets are guest-local only"
        );
        ensure!((0..=65535).contains(&port), "socket port");
        ensure!(
            self.nullable(socket, ":port")? == N(0),
            "socket already bound"
        );
        ensure!(
            self.cache
                .keys()
                .filter(|k| k.starts_with(":socket:"))
                .count()
                < 16,
            "virtual socket limit"
        );
        let port = if port == 0 {
            // The application may listen for this server; its port is then a real one.
            self.host
                .and_then(|host| host.listen())
                .map(i64::from)
                .or_else(|| {
                    (49152..49168).find(|p| !self.cache.contains_key(&format!(":socket:{p}")))
                })
                .context("virtual ports exhausted")?
        } else {
            port
        };
        let key = format!(":socket:{port}");
        ensure!(!self.cache.contains_key(&key), "virtual port in use");
        self.set(socket, ":port", N(port))?;
        self.pin();
        self.cache.insert(key, socket.clone());
        Ok(())
    }

    fn socket_connect(&mut self, socket: &V, address: &V) -> Result<()> {
        self.socket_open(socket)?;
        ensure!(
            self.nullable(socket, ":input")? == N(0),
            "socket already connected"
        );
        let host = self.field(address, "host", "socket host")?.text()?;
        ensure!(
            matches!(host, "localhost" | "127.0.0.1" | "::1"),
            "virtual sockets are guest-local only"
        );
        let port = self.field(address, "port", "socket port")?.num()?;
        let listener = self
            .cache
            .get(&format!(":socket:{port}"))
            .cloned()
            .context("virtual connection refused")?;
        self.socket_open(&listener)?;
        ensure!(
            self.get(&listener)?.items.len() < 16,
            "virtual accept queue limit"
        );
        ensure!(self.heap.len() + 7 <= self.object_room(), "object limit");
        ensure!(self.get(socket)?.fields.len() <= 124, "field limit");
        let peer = self.alloc("Ljava/net/Socket;")?;
        for (from, to) in [(socket, &peer), (&peer, socket)] {
            let pipe = self.stream("Lokio/Buffer;", vec![])?;
            let input = self.object("Ljava/io/InputStream;", ":pipe", pipe.clone())?;
            let output = self.object("Ljava/io/OutputStream;", ":pipe", pipe)?;
            self.set(&output, ":writer", N(1))?;
            self.set(from, ":output", output)?;
            self.set(to, ":input", input)?;
        }
        self.set(socket, ":port", N(port))?;
        self.edit(&listener)?.items.push(peer);
        Ok(())
    }

    pub(super) fn sockets(&mut self, m: &Member, args: &[V]) -> Result<Option<V>> {
        let out = match (&*m.class, &*m.name, args) {
            ("Ljava/net/InetSocketAddress;", "<init>", [r, S(host), N(port)]) => {
                self.set(r, "host", S(host.clone()))?;
                self.set(r, "port", N(*port))?;
                N(0)
            }
            ("Ljava/net/InetSocketAddress;", "<init>", [r, N(port)]) => {
                self.set(r, "host", S("localhost".into()))?;
                self.set(r, "port", N(*port))?;
                N(0)
            }
            ("Ljava/net/InetSocketAddress;", "getPort", [r]) => {
                self.field(r, "port", "socket port")?.clone()
            }
            ("Ljava/net/ServerSocket;" | "Ljava/net/Socket;", "<init>", [r]) => {
                self.set(r, ":closed", N(0))?;
                N(0)
            }
            ("Ljava/net/ServerSocket;", "<init>", [r, N(port)] | [r, N(port), N(_)]) => {
                self.socket_bind(r, "localhost", *port)?;
                N(0)
            }
            ("Ljava/net/ServerSocket;", "bind", [r, address, ..]) => {
                let host = self
                    .field(address, "host", "socket host")?
                    .text()?
                    .to_owned();
                let port = self.field(address, "port", "socket port")?.num()?;
                self.socket_bind(r, &host, port)?;
                N(0)
            }
            ("Ljava/net/Socket;", "connect", [r, address, ..]) => {
                self.socket_connect(r, address)?;
                N(0)
            }
            ("Ljava/net/Socket;", "<init>", [r, S(host), N(port)]) => {
                let address =
                    self.object("Ljava/net/InetSocketAddress;", "host", S(host.clone()))?;
                self.set(&address, "port", N(*port))?;
                self.socket_connect(r, &address)?;
                N(0)
            }
            ("Ljava/net/ServerSocket;", "accept", [r]) => {
                self.socket_open(r)?;
                if self.get(r)?.items.is_empty() {
                    return Err(self.park());
                }
                self.edit(r)?.items.remove(0)
            }
            ("Ljava/net/ServerSocket;" | "Ljava/net/Socket;", "isClosed", [r]) => {
                N((self.nullable(r, ":closed")? == N(1)) as i64)
            }
            ("Ljava/net/ServerSocket;", "getLocalPort", [r]) => match self.nullable(r, ":port")? {
                N(0) => N(-1),
                port => port,
            },
            ("Ljava/net/Socket;", "getInetAddress", [_]) => self.alloc("Ljava/net/InetAddress;")?,
            // Only a loopback connection exists here.
            ("Ljava/net/InetAddress;", "isLoopbackAddress", [_]) => N(1),
            ("Ljava/net/InetAddress;", "isAnyLocalAddress", [_]) => N(0),
            ("Ljava/net/InetAddress;", "getHostAddress", [_]) => S("127.0.0.1".into()),
            ("Ljava/net/Socket;", "getInputStream" | "getOutputStream", [r]) => {
                self.socket_open(r)?;
                self.field(
                    r,
                    if &*m.name == "getInputStream" {
                        ":input"
                    } else {
                        ":output"
                    },
                    "unconnected socket",
                )?
                .clone()
            }
            ("Ljava/net/ServerSocket;" | "Ljava/net/Socket;", "close", [r]) => {
                if &*m.class == "Ljava/net/ServerSocket;" {
                    let port = self.nullable(r, ":port")?.num()?;
                    let key = format!(":socket:{port}");
                    if self.cache.get(&key) == Some(r) {
                        self.cache.remove(&key);
                    }
                    let pending = std::mem::take(&mut self.edit(r)?.items);
                    for peer in pending {
                        self.sockets(&Member::host("Ljava/net/Socket;", "close"), &[peer])?;
                    }
                }
                for key in [":input", ":output"] {
                    if let pipe @ R(_) = self.nullable(r, key)? {
                        self.virtual_stream("close", &pipe, &[], 0)?;
                    }
                }
                self.set(r, ":closed", N(1))?;
                N(0)
            }
            ("Ljava/net/ServerSocket;" | "Ljava/net/Socket;", "setSoTimeout", [r, N(timeout)]) => {
                ensure!(*timeout >= 0, "socket timeout");
                self.set(r, ":timeout", N(*timeout))?;
                N(0)
            }
            ("Ljava/net/ServerSocket;", "setReuseAddress", [r, flag]) => {
                self.set(r, ":reuse", flag.clone())?;
                N(0)
            }
            _ => return Ok(None),
        };
        Ok(Some(out))
    }

    pub(crate) fn virtual_stream(
        &mut self,
        name: &str,
        stream: &V,
        args: &[V],
        depth: usize,
    ) -> Result<Option<V>> {
        let Some(pipe) = self.get(stream)?.fields.get(":pipe").cloned() else {
            return Ok(None);
        };
        let writer = self.nullable(stream, ":writer")? == N(1);
        if name == "close" {
            self.set(
                &pipe,
                if writer {
                    ":writeClosed"
                } else {
                    ":readClosed"
                },
                N(1),
            )?;
            return Ok(Some(N(0)));
        }
        ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
        ensure!(
            self.nullable(&pipe, ":readClosed")? != N(1),
            "virtual pipe reader closed"
        );
        if name == "write" {
            ensure!(
                writer && self.nullable(&pipe, ":writeClosed")? != N(1),
                "virtual pipe writer closed"
            );
            let bytes = match args {
                [N(byte)] => vec![*byte as u8],
                [bytes] => {
                    ensure!(self.get(bytes)?.items.len() <= 65536, "virtual pipe limit");
                    self.bytes_of(bytes)?
                }
                [bytes, N(start), N(count)] => {
                    ensure!((0..=65536).contains(count), "virtual pipe limit");
                    self.byte_part(bytes, &[N(*start), N(*count)])?
                }
                _ => bail!("unsupported virtual write"),
            };
            ensure!(
                self.unread(&pipe)?.len() + bytes.len() <= 65536,
                "virtual pipe limit"
            );
            self.append(&pipe, &bytes)?;
            return Ok(Some(N(0)));
        }
        if name == "flush" {
            return Ok(Some(N(0)));
        }
        if name == "available" {
            return Ok(Some(N(self.unread(&pipe)?.len() as i64)));
        }
        if name == "read" {
            ensure!(!writer, "virtual pipe is write-only");
            if let [bytes] = args {
                if self.get(bytes)?.items.is_empty() {
                    return Ok(Some(N(0)));
                }
            }
            if let [bytes, N(start), N(0)] = args {
                ensure!(
                    *start >= 0 && *start as usize <= self.get(bytes)?.items.len(),
                    "socket read range"
                );
                return Ok(Some(N(0)));
            }
            ensure!(
                !self.unread(&pipe)?.is_empty() || self.nullable(&pipe, ":writeClosed")? == N(1),
                "virtual read would block: resumable guest socket scheduling unavailable"
            );
            let mut input = vec![pipe];
            input.extend_from_slice(args);
            return self.http(
                &Member::host("Ljava/io/InputStream;", "read"),
                &input,
                depth,
            );
        }
        bail!("unsupported virtual stream operation {name}")
    }
}
