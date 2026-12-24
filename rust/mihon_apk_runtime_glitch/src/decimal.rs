// Decimal text arithmetic, so a displayed rating or price never passes through binary floating point.
use anyhow::{ensure, Context, Result};

pub(crate) fn plain(input: &str, scale: Option<i64>, strip: bool) -> Result<String> {
    ensure!(input.len() <= 80, "decimal length");
    let (base, exp) = if let Some((base, exp)) = input.split_once(['E', 'e']) {
        (base, exp.parse::<i32>()?)
    } else {
        (input, 0)
    };
    ensure!((-38..=38).contains(&exp), "decimal exponent");
    let negative = base.starts_with('-');
    let unsigned = base.strip_prefix(['+', '-']).unwrap_or(base);
    let (int, fraction) = unsigned.split_once('.').unwrap_or((unsigned, ""));
    let digits = format!("{int}{fraction}");
    ensure!(
        digits.len() <= 38 && digits.bytes().all(|n| n.is_ascii_digit()),
        "decimal digits"
    );
    let mut value = digits.parse::<u128>()?;
    let mut places = fraction.len() as i64 - i64::from(exp);
    if let Some(target) = scale {
        ensure!((-38..=38).contains(&target), "decimal scale");
        if target < places {
            let delta = (places - target) as u32;
            value = if delta > 38 {
                0
            } else {
                let divisor = 10u128.pow(delta);
                value / divisor + u128::from(value % divisor >= divisor / 2)
            };
        } else {
            value = value
                .checked_mul(
                    10u128
                        .checked_pow((target - places) as u32)
                        .context("decimal scale")?,
                )
                .context("decimal overflow")?;
        }
        places = target;
    }
    let mut text = value.to_string();
    if places > 0 {
        let width = places as usize + 1;
        text = format!("{text:0>width$}");
        text.insert(text.len() - places as usize, '.');
        if strip {
            text.truncate(text.trim_end_matches('0').trim_end_matches('.').len());
        }
    } else if value != 0 {
        text.push_str(&"0".repeat((-places) as usize))
    }
    if negative && value != 0 {
        text.insert(0, '-')
    }
    Ok(text)
}

pub(crate) fn divide(a: &str, b: &str, scale: i64) -> Result<String> {
    ensure!((0..=18).contains(&scale), "decimal scale");
    let parts = |text: &str| -> Result<(bool, u128, u32)> {
        let unsigned = text.strip_prefix(['+', '-']).unwrap_or(text);
        let (int, fraction) = unsigned.split_once('.').unwrap_or((unsigned, ""));
        let digits = format!("{int}{fraction}");
        ensure!(
            (1..=19).contains(&digits.len()) && digits.bytes().all(|n| n.is_ascii_digit()),
            "decimal digits"
        );
        Ok((
            text.starts_with('-'),
            digits.parse()?,
            fraction.len() as u32,
        ))
    };
    let ((negative, top, top_places), (minus, bottom, bottom_places)) = (parts(a)?, parts(b)?);
    ensure!(bottom != 0, "division by zero");
    let top = top
        .checked_mul(10u128.pow(bottom_places + scale as u32))
        .context("decimal overflow")?;
    let bottom = bottom
        .checked_mul(10u128.pow(top_places))
        .context("decimal overflow")?;
    let quotient = top / bottom + u128::from(top % bottom * 2 >= bottom);
    let sign = if negative != minus { "-" } else { "" };
    plain(&format!("{sign}{quotient}E-{scale}"), Some(scale), false)
}

#[test]
fn decimal_division_rounds_half_up() -> Result<()> {
    assert_eq!(divide("8.75", "2", 1)?, "4.4");
    assert_eq!(divide("1", "3", 4)?, "0.3333");
    assert_eq!(divide("-7", "2", 0)?, "-4");
    assert_eq!(divide("0.5", "0.25", 2)?, "2.00");
    assert_eq!(divide("0", "5", 1)?, "0.0");
    assert!(divide("1", "0", 2).is_err());
    assert!(divide("1", "2", 40).is_err());
    Ok(())
}

#[test]
fn decimal_half_up_and_scale() -> Result<()> {
    assert_eq!(plain("-1.005", Some(2), false)?, "-1.01");
    assert_eq!(plain(".004", Some(2), false)?, "0.00");
    assert_eq!(plain("4.500", None, true)?, "4.5");
    assert_eq!(plain("125", Some(-1), false)?, "130");
    assert_eq!(plain("1.2E-3", None, false)?, "0.0012");
    assert!(plain("1e9999", None, false).is_err());
    Ok(())
}
