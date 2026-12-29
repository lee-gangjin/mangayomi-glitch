use std::ffi::{c_char, CStr, CString};

#[no_mangle]
pub unsafe extern "C" fn glitch_decode_text(
    data: *const u8,
    size: usize,
    label: *const c_char,
) -> *mut c_char {
    let Some(codec) = mihon_apk_runtime::encoding_for(CStr::from_ptr(label).to_bytes()) else {
        return std::ptr::null_mut();
    };
    let text = codec.decode(std::slice::from_raw_parts(data, size)).0;
    let text = if text.contains('\0') {
        text.replace('\0', "\u{fffd}")
    } else {
        text.into_owned()
    };
    CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decode(bytes: &[u8], label: &CStr) -> Option<String> {
        let text = unsafe { glitch_decode_text(bytes.as_ptr(), bytes.len(), label.as_ptr()) };
        (!text.is_null()).then(|| unsafe { CString::from_raw(text) }.into_string().unwrap())
    }

    #[test]
    fn reads_korean_and_marks_what_it_cannot_read() {
        assert_eq!(decode(b"\xc7\xd1\xb1\xdb", c"euc-kr").unwrap(), "한글");
        assert_eq!(decode(b"\x8c\x63\xb9\xe6", c"CP949").unwrap(), "똠방");
        assert_eq!(decode(b"a\0\xc7", c"EUC-KR").unwrap(), "a\u{fffd}\u{fffd}");
        assert_eq!(decode(b"a", c"x-unknown"), None);
    }
}
