//! 萤火虫输入法窄 C ABI（唯一 `unsafe` 集中地）。
//!
//! 会话 ABI 见 `docs/技术方案.md` §5.3；配置 ABI 见 `docs/配置架构.md` §9。
//!
//! 硬契约：
//! - 绝不 panic 穿越 FFI：所有入口 `catch_unwind` 兜底，返回错误码 / NULL / 空候选；
//! - 纯 C、不透明句柄、UTF-8、错误用 `int32_t` 返回码；
//! - 本 crate 是唯一允许 `unsafe` 的地方（其它 crate 仍 `forbid(unsafe_code)`）；
//! - 不联网（`verify-no-network` 仍须通过）。

#![deny(unsafe_op_in_unsafe_fn)]
// C ABI entry points validate pointers inside catch_unwind; the crate exposes
// them as safe extern "C" functions by contract (see ime.h).
#![allow(clippy::not_unsafe_ptr_arg_deref)]

mod config;
mod data;
mod error;
mod samples;
mod session;
mod variant;

pub use config::{ime_config_init, ime_config_set};
pub use error::{
    IME_ERR_DISABLED, IME_ERR_INVALID_INPUT, IME_ERR_INVALID_UTF8, IME_ERR_IO, IME_ERR_LOCKED,
    IME_ERR_NOT_FOUND, IME_ERR_NULL, IME_ERR_PANIC, IME_ERR_PARSE, IME_ERR_UNKNOWN_KEY, IME_OK,
};
pub use session::*;
pub use session::{IME_KEY_COMMITTED, IME_KEY_CONSUMED, IME_KEY_PASS_THROUGH, IME_SELECT_PARTIAL};

/// FFI ABI 版本：宿主启动时应调用 [`ime_abi_version`] 校验；不匹配应拒绝使用。
pub const IME_ABI_VERSION: u32 = 1;

/// 返回 FFI ABI 版本（见 [`IME_ABI_VERSION`]）。
#[no_mangle]
pub extern "C" fn ime_abi_version() -> u32 {
    IME_ABI_VERSION
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn abi_version_is_reported() {
        assert_eq!(IME_ABI_VERSION, 1);
        assert_eq!(ime_abi_version(), IME_ABI_VERSION);
    }
}
