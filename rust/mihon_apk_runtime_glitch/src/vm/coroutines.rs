use super::*;

impl Vm<'_> {
    /// Work handed to a pool or a thread, done on the spot: its requests go out one after
    /// another under the limits of the call. What it throws waits for whoever asks for the result.
    fn worked(&mut self, work: &V) -> Result<V> {
        let callable = self.dex.find(&self.get(work)?.class, "call")?.is_some();
        let future = self.alloc("Ljava/util/concurrent/Future;")?;
        match self.call(work, if callable { "call" } else { "run" }, &[]) {
            Ok(done) => self.set(&future, "result", if callable { done } else { N(0) })?,
            Err(error) => {
                let thrown = self.caught(error)?;
                self.set(&future, "failure", thrown)?
            }
        }
        Ok(future)
    }
    pub(super) fn coroutines(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            (
                "Lkotlinx/coroutines/SupervisorKt;",
                "SupervisorJob$default",
                [parent, N(mask), _],
            ) => {
                let job = self.object("Lkotlinx/coroutines/Job;", "supervisor", N(1))?;
                if mask & 1 == 0 {
                    self.set(&job, "parent", parent.clone())?;
                }
                return Ok(job);
            }
            ("Lkotlinx/coroutines/CoroutineDispatcher;", "plus", [dispatcher, ctx]) => {
                let combined = self.object(
                    "Lkotlin/coroutines/CoroutineContext;",
                    "dispatcher",
                    dispatcher.clone(),
                )?;
                self.set(&combined, "context", ctx.clone())?;
                return Ok(combined);
            }
            // One guest call runs at a time, so a permit is free whenever it is asked for.
            ("Lkotlinx/coroutines/sync/SemaphoreKt;", "Semaphore$default", [N(permits), ..]) => {
                return self.object(
                    "Lkotlinx/coroutines/sync/Semaphore;",
                    "permits",
                    N(*permits),
                )
            }
            (
                "Lkotlinx/coroutines/sync/Semaphore;",
                "acquire" | "release" | "tryAcquire",
                [r, ..],
            ) => {
                let left = self.field(r, "permits", "semaphore")?.num()?;
                if &*m.name == "release" {
                    self.set(r, "permits", N(left + 1))?;
                    return Ok(N(0));
                }
                if &*m.name == "tryAcquire" && left == 0 {
                    return Ok(N(0));
                }
                ensure!(left > 0, "contended guest semaphore");
                self.set(r, "permits", N(left - 1))?;
                return if &*m.name == "tryAcquire" {
                    Ok(N(1))
                } else {
                    self.alloc("Lkotlin/Unit;")
                };
            }
            ("Ljava/util/concurrent/CountDownLatch;", "<init>", [r, N(count)]) => {
                self.set(r, "count", N(*count))?
            }
            ("Ljava/util/concurrent/CountDownLatch;", "countDown", [r]) => {
                let left = self.field(r, "count", "latch")?.num()?;
                self.set(r, "count", N((left - 1).max(0)))?
            }
            ("Ljava/util/concurrent/CountDownLatch;", "await" | "getCount", [r, ..]) => {
                if &*m.name == "await" && self.field(r, "count", "latch")?.num()? > 0 {
                    self.dispatch_messages()?;
                    self.poll_webviews()?;
                }
                let left = self.field(r, "count", "latch")?.num()?;
                if &*m.name == "getCount" {
                    return Ok(N(left));
                }
                ensure!(left == 0 || args.len() > 1, "latch needs an external event");
                return Ok(N((left == 0) as i64));
            }
            (
                "Lkotlinx/coroutines/CompletableJob;" | "Lkotlinx/coroutines/Job;",
                "plus",
                [job, ctx],
            ) => {
                let combined =
                    self.object("Lkotlin/coroutines/CoroutineContext;", "job", job.clone())?;
                self.set(&combined, "context", ctx.clone())?;
                return Ok(combined);
            }
            ("Lkotlinx/coroutines/CoroutineScopeKt;", "CoroutineScope", [ctx]) => {
                return self.object(
                    "Lkotlinx/coroutines/CoroutineScope;",
                    "context",
                    ctx.clone(),
                );
            }
            ("Lkotlinx/coroutines/CoroutineScope;", "getCoroutineContext", [scope]) => {
                return self.field(scope, "context", "scope context").cloned()
            }
            ("Ljava/util/concurrent/locks/ReentrantLock;", "newCondition", [r]) => {
                return self.object("Ljava/util/concurrent/locks/Condition;", "lock", r.clone());
            }
            ("Ljava/util/concurrent/locks/Condition;", "awaitNanos", [_, N(nanos), _]) => {
                self.pause((*nanos).max(0))?;
                return Ok(N(0));
            }
            // One thread runs everything, so work handed to a pool is done on the spot and its result kept for whoever asks.
            ("Ljava/util/concurrent/Executors;", name, _) if name.starts_with("new") => {
                return self.alloc("Ljava/util/concurrent/ExecutorService;");
            }
            (
                "Ljava/util/concurrent/ExecutorService;" | "Ljava/util/concurrent/Executor;",
                "submit" | "execute",
                [_, work],
            ) => {
                return self.worked(work);
            }
            (
                "Ljava/util/concurrent/FutureTask;" | "Ljava/lang/Thread;",
                "<init>",
                [r, work, ..],
            ) => self.set(r, "work", work.clone())?,
            ("Ljava/lang/Thread;", "<init>", [_]) => {}
            ("Ljava/util/concurrent/FutureTask;", "run", [r])
            | ("Ljava/lang/Thread;", "start" | "run", [r]) => {
                // A thread with no work handed to it runs what its own class defines.
                let work = match self.get(r)?.fields.get("work") {
                    Some(work @ R(_)) => work.clone(),
                    _ if &*m.name == "start"
                        && self.dex.find(&self.get(r)?.class, "run")?.is_some() =>
                    {
                        r.clone()
                    }
                    _ => return Ok(N(0)),
                };
                if &*m.class == "Ljava/lang/Thread;" {
                    self.start_thread(r, &work)?;
                } else {
                    let done = self.worked(&work)?;
                    for (key, value) in self.get(&done)?.fields.clone() {
                        self.set(r, &key, value)?;
                    }
                }
            }
            (
                "Ljava/lang/Thread;",
                "join" | "setDaemon" | "setName" | "setPriority" | "isDaemon",
                [_, ..],
            ) => {}
            ("Ljava/lang/Thread;", "isAlive", [r]) => return self.nullable(r, ":parked"),
            ("Ljava/util/concurrent/ExecutorService;", "invokeAll", [_, tasks]) => {
                let done = self.alloc("Ljava/util/ArrayList;")?;
                for work in self.copy_items(tasks)? {
                    let future = self.worked(&work)?;
                    self.edit(&done)?.items.push(future);
                }
                return Ok(done);
            }
            (
                "Ljava/util/concurrent/Future;" | "Ljava/util/concurrent/FutureTask;",
                "get",
                [r] | [r, _, _, _],
            ) => {
                if let Some(cause) = self.get(r)?.fields.get("failure").cloned() {
                    let failed = self.alloc("Ljava/util/concurrent/ExecutionException;")?;
                    *self.edit(&failed)?.buffer = self.get(&cause)?.buffer.to_string();
                    self.set(&failed, "cause", cause)?;
                    return Err(self.thrown(&failed)?.into());
                }
                return self.field(r, "result", "future").cloned();
            }
            (
                "Ljava/util/concurrent/Future;" | "Ljava/util/concurrent/FutureTask;",
                "isDone",
                [_],
            )
            | (
                "Ljava/util/concurrent/ExecutorService;",
                "awaitTermination" | "isShutdown" | "isTerminated",
                [_, ..],
            ) => return Ok(N(1)),
            ("Ljava/util/concurrent/Future;", "cancel" | "isCancelled", [_, ..]) => {
                return Ok(N(0))
            }
            ("Ljava/util/concurrent/ExecutorService;", "shutdown", [_]) => return Ok(N(0)),
            ("Ljava/util/concurrent/ExecutorService;", "shutdownNow", [_]) => {
                return self.alloc("Ljava/util/ArrayList;");
            }
            ("Ljava/lang/Thread;", "currentThread", []) => {
                return self.alloc("Ljava/lang/Thread;");
            }
            // The one thread is interrupted when its call is cancelled.
            ("Ljava/lang/Thread;", "isInterrupted", [_]) => {
                return Ok(N(self.cancel.load(Ordering::Relaxed) as i64));
            }
            ("Ljava/lang/Thread;", "interrupt", [_]) => return Ok(N(0)),
            ("Ljava/lang/Thread;", "sleep", [N(millis), _]) => {
                self.pause(millis.checked_mul(1_000_000).context("wait limit")?)?;
                return Ok(N(0));
            }
            ("Ljava/util/concurrent/locks/ReentrantReadWriteLock;", "<init>", [r]) => {
                for (key, kind) in [("readLock", "ReadLock"), ("writeLock", "WriteLock")] {
                    let kind =
                        format!("Ljava/util/concurrent/locks/ReentrantReadWriteLock${kind};");
                    let lock = self.object(&kind, "count", N(0))?;
                    self.set(r, key, lock)?;
                }
            }
            (
                "Ljava/util/concurrent/locks/ReentrantReadWriteLock;",
                "readLock" | "writeLock",
                [r],
            ) => return self.field(r, &m.name, "lock").cloned(),
            ("Ljava/util/concurrent/locks/ReentrantLock;", "<init>", [r] | [r, N(_)]) => {
                self.set(r, "count", N(0))?
            }
            (
                "Ljava/util/concurrent/locks/ReentrantLock;"
                | "Ljava/util/concurrent/locks/ReentrantReadWriteLock$ReadLock;"
                | "Ljava/util/concurrent/locks/ReentrantReadWriteLock$WriteLock;"
                | "Ljava/util/concurrent/locks/Lock;",
                "lock" | "unlock",
                [r],
            ) => {
                let count = self.field(r, "count", "lock")?.num()?;
                let count = if &*m.name == "lock" {
                    count + 1
                } else {
                    count - 1
                };
                ensure!(count >= 0, "unbalanced unlock");
                self.set(r, "count", N(count))?
            }
            ("Landroid/os/Looper;", "getMainLooper" | "myLooper", []) => {
                if let Some(queue) = self.cache.get("android.os.Looper") {
                    return Ok(queue.clone());
                }
                let queue = self.alloc(class)?;
                self.pin();
                self.cache.insert("android.os.Looper".into(), queue.clone());
                return Ok(queue);
            }
            ("Landroid/os/Handler;", "<init>", [r, queue]) => {
                ensure!(
                    self.cache.get("android.os.Looper") == Some(queue),
                    "unknown message loop"
                );
                self.set(r, "queue", queue.clone())?;
            }
            ("Landroid/os/Handler;", "post", [r, action]) => {
                let queue = self.field(r, "queue", "missing message loop")?.clone();
                ensure!(self.get(&queue)?.items.len() < 64, "message limit");
                self.edit(&queue)?.items.push(action.clone());
                return Ok(N(1));
            }

            ("Lkotlin/coroutines/jvm/internal/SpillingKt;", "nullOutSpilledVariable", [_]) => {
                return Ok(N(0))
            }
            ("Lkotlin/Lazy;", "isInitialized", [r]) => {
                return Ok(N(self.get(r)?.fields.contains_key("value") as i64))
            }
            ("Lkotlin/Lazy;", "getValue", [r]) => {
                if let Some(v) = self.get(r)?.fields.get("value") {
                    return Ok(v.clone());
                }
                let init = self.field(r, "init", "unbound lazy").cloned()?;
                let ty = self.get(&init)?.class.clone();
                let (unit, callee) = self
                    .dex
                    .find(&ty, "invoke")?
                    .context("missing initializer")?;
                let value = self.execute(unit, callee, &[init], depth + 1)?;
                self.set(r, "value", value.clone())?;
                return Ok(value);
            }
            ("Lkotlin/coroutines/AbstractCoroutineContextElement;", "<init>", [r, key]) => {
                self.set(r, "getKey", key.clone())?
            }
            ("Lkotlin/coroutines/jvm/internal/ContinuationImpl;", "<init>", [r, c]) => {
                self.set(r, "completion", c.clone())?
            }
            ("Lkotlin/coroutines/intrinsics/IntrinsicsKt;", "getCOROUTINE_SUSPENDED", []) => {
                return Ok(N(i64::MIN))
            }
            ("Lkotlin/ResultKt;", "throwOnFailure", [v]) => {
                if matches!(v, R(_)) && &*self.get(v)?.class == "Lkotlin/Result$Failure;" {
                    let exception = self.field(v, "exception", "failure exception")?;
                    return Err(self.thrown(exception)?.into());
                }
            }
            ("Lkotlin/ResultKt;", "createFailure", [r]) => {
                return self.object("Lkotlin/Result$Failure;", "exception", r.clone());
            }
            ("Lkotlin/Result;", "exceptionOrNull-impl", [v]) => {
                if matches!(v, R(_)) && &*self.get(v)?.class == "Lkotlin/Result$Failure;" {
                    return self.field(v, "exception", "failure exception").cloned();
                }
                return Ok(N(0));
            }
            ("Lkotlin/Result;", "constructor-impl", [v]) => return Ok(v.clone()),
            ("Lkotlin/Result;", "isSuccess-impl", [v]) => {
                return Ok(N((!matches!(v, R(_))
                    || &*self.get(v)?.class != "Lkotlin/Result$Failure;")
                    as i64))
            }
            (
                "Lkotlinx/coroutines/TimeoutKt;",
                "withTimeout-KLykuaI" | "withTimeoutOrNull-KLykuaI" | "withTimeoutOrNull",
                [N(t), _, lambda, _],
            ) => {
                // The plain form counts milliseconds, the Duration form doubled nanoseconds.
                let t = &if m.name.contains('-') {
                    *t
                } else {
                    t.saturating_mul(2_000_000)
                };
                ensure!(
                    *t > 0 && t % 2 == 0 && self.pending.is_none() && depth < 16,
                    "timeout range"
                );
                let start = std::time::Instant::now();
                let scope = self.alloc("Lkotlinx/coroutines/CoroutineScope;")?;
                let (unit, method) = self.method(lambda, "invoke", "missing coroutine body")?;
                let result =
                    self.execute(unit, method, &[lambda.clone(), scope, N(0)], depth + 1)?;
                let result = self.complete(result)?;
                if start.elapsed().as_nanos() > (*t / 2) as u128 {
                    ensure!(m.name.contains("OrNull"), "coroutine timeout");
                    return Ok(N(0));
                }
                return Ok(result);
            }
            ("Lkotlin/LazyKt;", "lazy", [init] | [_, init]) => {
                return self.object("Lkotlin/Lazy;", "init", init.clone());
            }
            ("Lkotlinx/coroutines/sync/MutexKt;", "Mutex$default", [N(0), _, _]) => {
                return self.alloc("Lkotlinx/coroutines/sync/Mutex;")
            }
            (
                "Lkotlinx/coroutines/BuildersKt;",
                "runBlockingK$default" | "runBlocking$default",
                [context, lambda, _, _],
            )
            | (
                "Lkotlinx/coroutines/BuildersKt;",
                "runBlocking",
                [context, lambda],
            ) => {
                ensure!(self.pending.is_none() && depth < 16, "nested runBlocking");
                let context = if matches!(args, [_, _, N(mask), _] if mask & 1 != 0) || *context == N(0) {
                    self.alloc("Lkotlin/coroutines/EmptyCoroutineContext;")?
                } else {
                    context.clone()
                };
                let scope = self.object("Lkotlinx/coroutines/CoroutineScope;", "context", context)?;
                let (unit, method) = self.method(lambda, "invoke", "missing coroutine body")?;
                let result =
                    self.execute(unit, method, &[lambda.clone(), scope, N(0)], depth + 1)?;
                return self.complete(result);
            }
            ("Lkotlinx/coroutines/sync/Mutex;", "lock", [r, owner, _]) => {
                ensure!(
                    !self.get(r)?.fields.contains_key("lock"),
                    "contended guest mutex"
                );
                self.set(r, "lock", owner.clone())?;
                return self.alloc("Lkotlin/Unit;");
            }
            ("Lkotlinx/coroutines/sync/Mutex;", "unlock", [r, owner]) => {
                ensure!(
                    self.edit(r)?.fields.remove("lock").as_ref() == Some(owner),
                    "invalid unlock"
                );
            }
            ("Lkotlin/coroutines/jvm/internal/SuspendLambda;", "<init>", [r, _, c]) => {
                self.set(r, "completion", c.clone())?
            }
            ("Lkotlinx/coroutines/Dispatchers;", "getIO" | "getDefault" | "getMain", []) => {
                return self.object(
                    "Lkotlinx/coroutines/CoroutineDispatcher;",
                    "name",
                    S(m.name.clone()),
                );
            }
            (
                "Lkotlinx/coroutines/BuildersKt;",
                "launch$default",
                [scope, _, N(0), block, _, _],
            ) => {
                ensure!(self.pending.is_none() && depth < 16, "nested launch");
                let job = self.alloc("Lkotlinx/coroutines/Job;")?;
                if let Some(queue) = self.cache.get("androidx.preference.changing").cloned() {
                    let jobs = &mut self.edit(&queue)?.items;
                    ensure!(jobs.len() < 96, "preference job limit");
                    jobs.extend([job.clone(), scope.clone(), block.clone()]);
                } else {
                    self.run_job(&job, scope, block, depth)?;
                }
                return Ok(job);
            }
            ("Lkotlinx/coroutines/Job;", "isCompleted" | "isCancelled" | "isActive", [job]) => {
                if self.get(job)?.fields.contains_key("supervisor") {
                    let cancelled = self.cancel.load(Ordering::Relaxed);
                    return Ok(N(((&*m.name == "isActive") != cancelled) as i64));
                }
                return Ok(N((&*m.name == "isCompleted"
                    || &*m.name == "isCancelled" && self.get(job)?.fields.contains_key("failure"))
                    as i64));
            }
            // A call is cancelled as a whole, so a job or a scope the package cancels has nothing left to stop.
            (
                "Lkotlinx/coroutines/Job;"
                | "Lkotlinx/coroutines/Job$DefaultImpls;"
                | "Lkotlinx/coroutines/CoroutineScopeKt;",
                "cancel$default",
                [_, _, _, _] | [_, _, _, _, _],
            ) => {}
            ("Lkotlinx/coroutines/CoroutineScopeKt;", "isActive", [_]) => {
                return Ok(N(!self.cancel.load(Ordering::Relaxed) as i64));
            }
            ("Lkotlinx/coroutines/DelayKt;", "delay" | "delay-VtjQ1oo", [N(time), _, _]) => {
                let nanos = if &*m.name == "delay" {
                    time.checked_mul(1_000_000).context("wait limit")?
                } else if time & 1 == 0 {
                    time / 2
                } else {
                    (time >> 1).checked_mul(1_000_000).context("wait limit")?
                };
                self.pause(nanos.max(0))?;
                return self.alloc("Lkotlin/Unit;");
            }
            ("Lkotlinx/coroutines/CoroutineScopeKt;", "coroutineScope", [lambda, c])
            | ("Lkotlinx/coroutines/BuildersKt;", "withContext", [_, lambda, c]) => {
                let scope = self.alloc("Lkotlinx/coroutines/CoroutineScope;")?;
                if let [context, _, _] = args {
                    self.set(&scope, "context", context.clone())?;
                }
                let (unit, method) = self.method(lambda, "invoke", "missing coroutine body")?;
                return self.execute(unit, method, &[lambda.clone(), scope, c.clone()], depth + 1);
            }
            (
                "Lkotlinx/coroutines/BuildersKt;",
                "async$default",
                [scope, ctx, N(0), lambda, _, _],
            ) => {
                let scope = if ctx == &N(0) {
                    scope.clone()
                } else {
                    self.object(
                        "Lkotlinx/coroutines/CoroutineScope;",
                        "context",
                        ctx.clone(),
                    )?
                };
                let d = self.object("Lkotlinx/coroutines/Deferred;", "scope", scope.clone())?;
                self.set(&d, "lambda", lambda.clone())?;
                return Ok(d);
            }
            (
                "Lkotlinx/coroutines/CompletableDeferredKt;",
                "CompletableDeferred$default",
                [parent, N(mask), _],
            ) if *parent == N(0) || mask & 1 != 0 => {
                return self.alloc("Lkotlinx/coroutines/CompletableDeferred;")
            }
            (
                "Lkotlinx/coroutines/CompletableDeferred;",
                name @ ("complete" | "completeExceptionally"),
                [d, value],
            ) => {
                let fields = &self.get(d)?.fields;
                if fields.contains_key("result") || fields.contains_key("failure") {
                    return Ok(N(0));
                }
                self.set(
                    d,
                    if name == "complete" {
                        "result"
                    } else {
                        "failure"
                    },
                    value.clone(),
                )?;
                return Ok(N(1));
            }
            ("Lkotlinx/coroutines/CompletableDeferred;", "isCompleted", [d]) => {
                let fields = &self.get(d)?.fields;
                return Ok(N(
                    (fields.contains_key("result") || fields.contains_key("failure")) as i64,
                ));
            }
            ("Lkotlinx/coroutines/CompletableDeferred;", name @ ("await" | "join"), [d, _]) => {
                if self.get(d)?.fields.is_empty() {
                    self.dispatch_messages()?;
                    self.poll_webviews()?;
                }
                let fields = &self.get(d)?.fields;
                ensure!(
                    fields.contains_key("result") || fields.contains_key("failure"),
                    "deferred needs an external event"
                );
                if name == "join" {
                    return self.alloc("Lkotlin/Unit;");
                }
                if let Some(failure) = fields.get("failure").cloned() {
                    return Err(self.thrown(&failure)?.into());
                }
                return self.field(d, "result", "deferred").cloned();
            }
            ("Lkotlinx/coroutines/Deferred;", "await", [d, _]) => {
                return self.await_deferred(d, depth)
            }
            ("Lkotlinx/coroutines/AwaitKt;", "awaitAll", [tasks, _]) => {
                let out = self.alloc("Ljava/util/List;")?;
                ensure!(self.get(tasks)?.items.len() <= 128, "deferred limit");
                for d in self.copy_items(tasks)? {
                    let value = self.await_deferred(&d, depth)?;
                    self.edit(&out)?.items.push(value);
                }
                return Ok(out);
            }
            ("Lkotlin/Result;", "isFailure-impl", [v]) => {
                return Ok(N(
                    (matches!(v, R(_)) && &*self.get(v)?.class == "Lkotlin/Result$Failure;") as i64,
                ))
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
