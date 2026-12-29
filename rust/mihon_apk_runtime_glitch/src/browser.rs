use crate::{Headers, Response};
use anyhow::Result;
use std::{
    sync::{atomic::AtomicBool, Arc, Mutex},
    time::Instant,
};

#[derive(Clone, Debug)]
pub struct BrowserSettings {
    pub javascript: bool,
    pub storage: bool,
    pub user_agent: Option<String>,
    pub width: u32,
    pub height: u32,
    pub wide_viewport: bool,
    pub overview: bool,
    pub media_requires_gesture: bool,
}
impl Default for BrowserSettings {
    fn default() -> Self {
        Self {
            javascript: false,
            storage: false,
            user_agent: None,
            width: 800,
            height: 600,
            wide_viewport: false,
            overview: false,
            media_requires_gesture: true,
        }
    }
}

pub enum BrowserCommand {
    Navigate {
        url: String,
        headers: Headers,
        settings: BrowserSettings,
    },
    LoadData {
        base_url: String,
        data: String,
        mime: String,
        encoding: String,
        settings: BrowserSettings,
    },
    Evaluate {
        id: u64,
        script: String,
    },
    Respond {
        id: u64,
        response: Response,
    },
    Expose { name: String, methods: Vec<String> },
    RemoveInterface(String),
    Poll,
    Stop,
}

pub enum BrowserEvent {
    Request {
        id: u64,
        url: String,
        method: String,
        headers: Headers,
        body: Vec<u8>,
        main_frame: bool,
    },
    PageStarted(String),
    PageFinished(String),
    Evaluation {
        id: u64,
        json: String,
    },
    NavigationError {
        url: String,
        method: String,
        code: i32,
        description: String,
        main_frame: bool,
    },
    JavascriptCall { name: String, method: String, arguments: Vec<String> },
    Error(String),
    Idle,
}

pub trait Browser: Send {
    fn exchange(
        &mut self,
        command: BrowserCommand,
        cancel: &AtomicBool,
        deadline: Instant,
    ) -> Result<BrowserEvent>;
    fn close(&mut self);
}

pub(crate) struct BrowserSession {
    pub driver: Option<Box<dyn Browser>>,
    pub deadline: Instant,
}
impl Drop for BrowserSession {
    fn drop(&mut self) {
        if let Some(driver) = &mut self.driver {
            driver.close();
        }
    }
}
pub(crate) type BrowserHandle = Arc<Mutex<BrowserSession>>;
