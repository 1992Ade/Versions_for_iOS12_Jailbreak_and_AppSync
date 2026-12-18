//! Free Grind Retro core.
//!
//! A small C interface over the `grindr` crate, the Grindr API transport
//! written for Open Grind (MIT). The iOS app (Objective-C, UIKit) calls these
//! functions from background queues: every call blocks on a shared Tokio
//! runtime and returns a JSON string the caller frees with `fg_free`.
//!
//! Persistence lives in the directory given to `fg_init`:
//! - `device.json`  generated device identity, kept across sign-ins
//! - `session.json` durable credentials (auth token), rewritten on change
//! - `signing.json` device signing key used for media uploads

use std::ffi::{c_char, c_void, CStr, CString};
use std::path::PathBuf;
use std::sync::Mutex;

use grindr::{
	AuthEvent, Bytes, Credentials, DeviceInfo, DeviceSigningKey, GrindrClient,
	GrindrError, MediaFetcher, MediaRequest, Method, Session, WsCommand,
	WsConnectionState,
};
use once_cell::sync::{Lazy, OnceCell};
use serde_json::{json, Value};
use tokio::runtime::Runtime;

static RUNTIME: Lazy<Runtime> = Lazy::new(|| {
	tokio::runtime::Builder::new_multi_thread()
		.worker_threads(2)
		.enable_all()
		.thread_name("fgcore")
		.build()
		.expect("tokio runtime")
});

struct Core {
	dir: PathBuf,
	client: GrindrClient,
}

static CORE: OnceCell<Core> = OnceCell::new();

/// Callback for websocket events: (event type, full event JSON, context).
pub type FgEventCallback =
	extern "C" fn(event_type: *const c_char, json: *const c_char, ctx: *mut c_void);

struct Listener {
	cb: FgEventCallback,
	ctx: usize,
}

static LISTENER: Mutex<Option<Listener>> = Mutex::new(None);

fn emit(event_type: &str, payload: &Value) {
	let guard = LISTENER.lock().unwrap();
	if let Some(listener) = guard.as_ref() {
		let t = CString::new(event_type).unwrap_or_default();
		let j = CString::new(payload.to_string()).unwrap_or_default();
		(listener.cb)(t.as_ptr(), j.as_ptr(), listener.ctx as *mut c_void);
	}
}

fn cstr(ptr: *const c_char) -> Option<String> {
	if ptr.is_null() {
		return None;
	}
	unsafe { CStr::from_ptr(ptr) }
		.to_str()
		.ok()
		.map(str::to_owned)
}

fn out(value: Value) -> *mut c_char {
	CString::new(value.to_string())
		.unwrap_or_default()
		.into_raw()
}

fn error_json(error: &GrindrError) -> Value {
	json!({ "ok": false, "error": error.to_string() })
}

fn read_json<T: serde::de::DeserializeOwned>(path: &PathBuf) -> Option<T> {
	std::fs::read(path)
		.ok()
		.and_then(|bytes| serde_json::from_slice(&bytes).ok())
}

fn write_json<T: serde::Serialize>(path: &PathBuf, value: &T) {
	if let Ok(bytes) = serde_json::to_vec(value) {
		let tmp = path.with_extension("tmp");
		if std::fs::write(&tmp, bytes).is_ok() {
			let _ = std::fs::rename(&tmp, path);
		}
	}
}

fn core() -> Option<&'static Core> {
	CORE.get()
}

/// Keeps `session.json` and `signing.json` in step with the client, and
/// forwards auth events (signed out, banned) to the app.
fn spawn_watchers(core: &'static Core) {
	let mut sessions = core.client.session_receiver();
	let session_path = core.dir.join("session.json");
	RUNTIME.spawn(async move {
		loop {
			let current = sessions.borrow_and_update().clone();
			match current {
				Some(session) => write_json(&session_path, &session.credentials),
				None => {
					let _ = std::fs::remove_file(&session_path);
				}
			}
			if sessions.changed().await.is_err() {
				break;
			}
		}
	});

	let mut keys = core.client.signing_key_receiver();
	let key_path = core.dir.join("signing.json");
	RUNTIME.spawn(async move {
		loop {
			if let Some(key) = keys.borrow_and_update().clone() {
				write_json(&key_path, &key);
			}
			if keys.changed().await.is_err() {
				break;
			}
		}
	});

	let mut auth = core.client.auth_event_receiver();
	RUNTIME.spawn(async move {
		while let Ok(event) = auth.recv().await {
			match event {
				AuthEvent::SignedOut => emit("fg.signed_out", &json!({})),
				AuthEvent::Banned(info) => {
					emit("fg.banned", &json!({ "info": format!("{info:?}") }))
				}
				_ => {}
			}
		}
	});
}

/// Initialises the core with a writable directory. Returns 1 when a saved
/// session was found, 0 when signed out, -1 on failure.
#[no_mangle]
pub extern "C" fn fg_init(dir: *const c_char) -> i32 {
	if let Some(core) = core() {
		return core.client.session_receiver().borrow().is_some() as i32;
	}
	let Some(dir) = cstr(dir) else { return -1 };
	let dir = PathBuf::from(dir);
	let _ = std::fs::create_dir_all(&dir);

	// panic = "abort": record the reason before the app dies, for the
	// crash report shown at the next launch.
	let panic_path = dir.join("panic.txt");
	std::panic::set_hook(Box::new(move |info| {
		let _ = std::fs::write(&panic_path, format!("Rust core panic: {info}"));
	}));

	let device_path = dir.join("device.json");
	let device: DeviceInfo = read_json(&device_path).unwrap_or_else(|| {
		let device = DeviceInfo::generate();
		write_json(&device_path, &device);
		device
	});

	let credentials: Option<Credentials> = read_json(&dir.join("session.json"));
	let has_session = credentials.is_some();
	let session = credentials.map(|credentials| Session {
		credentials,
		token: None,
	});

	let client = match GrindrClient::new(device, session) {
		Ok(client) => client,
		Err(_) => return -1,
	};

	if let Some(key) = read_json::<DeviceSigningKey>(&dir.join("signing.json")) {
		let client = client.clone();
		RUNTIME.block_on(async move {
			let _ = client.restore_signing_key(key).await;
		});
	}

	if CORE.set(Core { dir, client }).is_err() {
		return -1;
	}
	spawn_watchers(core().unwrap());
	has_session as i32
}

fn signed_in_result(
	result: Result<grindr::SignInResult, GrindrError>,
) -> *mut c_char {
	let Some(core) = core() else {
		return out(json!({ "ok": false, "error": "not initialised" }));
	};
	match result {
		Ok(signed) => {
			let client = core.client.clone();
			// Media uploads need a registered device key; failure is not fatal.
			let key = RUNTIME.block_on(async move { client.register_device_key().await });
			out(json!({
				"ok": true,
				"profileId": signed.profile_id,
				"restricted": signed.restriction.is_some(),
				"deviceKey": key.is_ok(),
			}))
		}
		Err(error) => out(error_json(&error)),
	}
}

#[no_mangle]
pub extern "C" fn fg_sign_in_email(
	email: *const c_char,
	password: *const c_char,
	geohash: *const c_char,
) -> *mut c_char {
	let (Some(core), Some(email), Some(password)) = (core(), cstr(email), cstr(password))
	else {
		return out(json!({ "ok": false, "error": "bad arguments" }));
	};
	let geohash = cstr(geohash);
	let client = core.client.clone();
	let result = RUNTIME.block_on(async move {
		client
			.sign_in_with_email_at_geohash(&email, &password, geohash.as_deref())
			.await
	});
	signed_in_result(result)
}

/// `provider`: "google" or "facebook" (access token), "apple" (authorization code).
#[no_mangle]
pub extern "C" fn fg_sign_in_third_party(
	provider: *const c_char,
	token: *const c_char,
	geohash: *const c_char,
) -> *mut c_char {
	let (Some(core), Some(provider), Some(token)) = (core(), cstr(provider), cstr(token))
	else {
		return out(json!({ "ok": false, "error": "bad arguments" }));
	};
	let geohash = cstr(geohash);
	let client = core.client.clone();
	let result = RUNTIME.block_on(async move {
		match provider.as_str() {
			"google" => {
				client
					.sign_in_with_google_at_geohash(&token, geohash.as_deref())
					.await
			}
			"facebook" => {
				client
					.sign_in_with_facebook_at_geohash(&token, geohash.as_deref())
					.await
			}
			_ => client.sign_in_with_apple(&token).await,
		}
	});
	signed_in_result(result)
}

#[no_mangle]
pub extern "C" fn fg_sign_out() {
	if let Some(core) = core() {
		let client = core.client.clone();
		RUNTIME.block_on(async move { client.sign_out().await });
		let _ = std::fs::remove_file(core.dir.join("session.json"));
		let _ = std::fs::remove_file(core.dir.join("signing.json"));
	}
}

/// Current account profile id, or an empty string.
#[no_mangle]
pub extern "C" fn fg_profile_id() -> *mut c_char {
	let id = core()
		.and_then(|core| {
			core.client
				.session_receiver()
				.borrow()
				.as_ref()
				.and_then(|session| session.credentials.profile_id.clone())
		})
		.unwrap_or_default();
	CString::new(id).unwrap_or_default().into_raw()
}

fn parse_method(method: &str) -> Method {
	match method {
		"POST" => Method::POST,
		"PUT" => Method::PUT,
		"PATCH" => Method::PATCH,
		"DELETE" => Method::DELETE,
		_ => Method::GET,
	}
}

fn response_json(result: Result<grindr::RawResponse, GrindrError>) -> *mut c_char {
	match result {
		Ok(response) => {
			let body = String::from_utf8_lossy(&response.body).into_owned();
			out(json!({ "ok": true, "status": response.status, "body": body }))
		}
		Err(error) => out(error_json(&error)),
	}
}

/// REST call. `body_json` may be null. Returns {ok, status, body} where body
/// is the raw response text (usually JSON).
#[no_mangle]
pub extern "C" fn fg_request(
	method: *const c_char,
	path: *const c_char,
	body_json: *const c_char,
) -> *mut c_char {
	let (Some(core), Some(method), Some(path)) = (core(), cstr(method), cstr(path)) else {
		return out(json!({ "ok": false, "error": "bad arguments" }));
	};
	let body: Option<Value> = cstr(body_json).and_then(|s| serde_json::from_str(&s).ok());
	let client = core.client.clone();
	let result = RUNTIME.block_on(async move {
		let mut request = client.request(parse_method(&method), &path);
		if let Some(body) = body.as_ref() {
			request = request.json(body);
		}
		request.send().await
	});
	response_json(result)
}

/// Upload raw bytes. `sign` != 0 signs the body with the device key (chat and
/// profile media uploads require it).
#[no_mangle]
pub extern "C" fn fg_upload(
	method: *const c_char,
	path: *const c_char,
	content_type: *const c_char,
	data: *const u8,
	len: usize,
	sign: i32,
) -> *mut c_char {
	let (Some(core), Some(method), Some(path), Some(content_type)) =
		(core(), cstr(method), cstr(path), cstr(content_type))
	else {
		return out(json!({ "ok": false, "error": "bad arguments" }));
	};
	if data.is_null() {
		return out(json!({ "ok": false, "error": "no data" }));
	}
	let bytes = Bytes::copy_from_slice(unsafe { std::slice::from_raw_parts(data, len) });
	let client = core.client.clone();
	let result = RUNTIME.block_on(async move {
		let request = client.request(parse_method(&method), &path);
		let request = if sign != 0 {
			request.signed_bytes(&content_type, bytes)
		} else {
			request.bytes(&content_type, bytes)
		};
		request.send().await
	});
	response_json(result)
}

/// Downloads a Grindr CDN (or GIPHY) file with the official app's headers.
/// Returns a buffer to free with `fg_free_bytes`, or null. `video` != 0 uses
/// the media player header set (album videos).
#[no_mangle]
pub extern "C" fn fg_fetch_media(
	url: *const c_char,
	video: i32,
	out_len: *mut usize,
) -> *mut u8 {
	let (Some(core), Some(url)) = (core(), cstr(url)) else {
		return std::ptr::null_mut();
	};
	let client = core.client.clone();
	let result = RUNTIME.block_on(async move {
		client
			.fetch_media(MediaRequest {
				url: &url,
				range: None,
				max_bytes: 64 * 1024 * 1024,
				fetcher: if video != 0 {
					MediaFetcher::MediaPlayer
				} else {
					MediaFetcher::ImageLoader
				},
			})
			.await
	});
	match result {
		Ok(response) if (200..300).contains(&response.status) => {
			let mut bytes = response.body.to_vec().into_boxed_slice();
			unsafe { *out_len = bytes.len() };
			let ptr = bytes.as_mut_ptr();
			std::mem::forget(bytes);
			ptr
		}
		_ => std::ptr::null_mut(),
	}
}

#[no_mangle]
pub extern "C" fn fg_free_bytes(ptr: *mut u8, len: usize) {
	if !ptr.is_null() {
		unsafe {
			drop(Box::from_raw(std::slice::from_raw_parts_mut(ptr, len)));
		}
	}
}

#[no_mangle]
pub extern "C" fn fg_free(ptr: *mut c_char) {
	if !ptr.is_null() {
		unsafe { drop(CString::from_raw(ptr)) };
	}
}

/// Registers the websocket listener and opens the connection. Events arrive
/// on a core thread: the app must hop to the main queue itself. Connection
/// changes arrive as `fg.ws_state` with {"connected": bool}.
#[no_mangle]
pub extern "C" fn fg_ws_start(cb: FgEventCallback, ctx: *mut c_void) {
	let Some(core) = core() else { return };
	*LISTENER.lock().unwrap() = Some(Listener {
		cb,
		ctx: ctx as usize,
	});

	static STARTED: OnceCell<()> = OnceCell::new();
	if STARTED.set(()).is_err() {
		return;
	}

	let client = core.client.clone();
	RUNTIME.spawn(async move {
		let mut events = client.ws_receiver();
		let mut state = client.connection_state();
		client.connect().await;
		loop {
			tokio::select! {
				event = events.recv() => match event {
					Ok(event) => emit(&event.event_type, &event.payload),
					Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
					Err(_) => break,
				},
				changed = state.changed() => {
					if changed.is_err() { break; }
					let connected = *state.borrow() == WsConnectionState::Connected;
					emit("fg.ws_state", &json!({ "connected": connected }));
				}
			}
		}
	});
}

/// Sends a websocket command; the reply comes back as an event carrying
/// the same `ref`. Returns 1 when queued.
#[no_mangle]
pub extern "C" fn fg_ws_send(
	command_type: *const c_char,
	ref_id: *const c_char,
	payload_json: *const c_char,
) -> i32 {
	let (Some(core), Some(command_type), Some(ref_id), Some(payload)) =
		(core(), cstr(command_type), cstr(ref_id), cstr(payload_json))
	else {
		return 0;
	};
	let Ok(payload) = serde_json::from_str::<Value>(&payload) else {
		return 0;
	};
	core.client
		.ws_sender()
		.try_send(WsCommand {
			r#type: command_type,
			ref_id,
			payload,
		})
		.is_ok() as i32
}

/// Foreground (1) or background (0): pauses token refresh and the socket
/// while the app is suspended.
#[no_mangle]
pub extern "C" fn fg_set_active(active: i32) {
	if let Some(core) = core() {
		core.client.set_active(active != 0);
	}
}

/// Library and targeted Grindr app versions, for the About screen.
#[no_mangle]
pub extern "C" fn fg_version() -> *mut c_char {
	out(json!({
		"core": env!("CARGO_PKG_VERSION"),
		"grindrApp": grindr::APP_VERSION,
	}))
}
