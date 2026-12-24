use crate::vm::{Vm, V, V::*};
use anyhow::{bail, ensure, Context, Result};

const OBS: &str = "Lrx/Observable;";
impl Vm<'_> {
    pub(crate) fn rx_single(&self, r: &V) -> Result<V> {
        let obs = self.get(r)?;
        ensure!(
            &*obs.class == OBS && obs.items.len() == 1,
            "expected one observable item"
        );
        Ok(obs.items[0].clone())
    }

    pub(crate) fn rx(&mut self, method: &str, args: &[V], depth: usize) -> Result<V> {
        let items = match (method, args) {
            ("just", items) if (1..=10).contains(&items.len()) => items.to_vec(),
            ("empty", []) => vec![],
            ("fromCallable", [f]) => {
                let (unit, callback) = self.method(f, "call", "missing Rx callback")?;
                vec![self.execute(unit, callback, std::slice::from_ref(f), depth + 1)?]
            }
            ("from", [r]) => self.copy_items(r)?,
            ("toBlocking", [r]) => return Ok(r.clone()),
            ("single", [r]) => return self.rx_single(r),
            ("first", [r]) => {
                return self
                    .get(r)?
                    .items
                    .first()
                    .cloned()
                    .context("empty observable")
            }
            ("toList", [r]) => {
                let list = self.alloc("Ljava/util/List;")?;
                self.edit(&list)?.items = self.copy_items(r)?;
                vec![list]
            }
            ("map" | "filter" | "flatMap" | "concatMap", [r, f]) => {
                let (unit, callback) = self.method(f, "call", "missing Rx callback")?;
                let mut out = vec![];
                for v in self.copy_items(r)? {
                    let mapped =
                        self.execute(unit, callback, &[f.clone(), v.clone()], depth + 1)?;
                    match method {
                        "map" => out.push(mapped),
                        "filter" => {
                            if self.get(&mapped)?.fields.get("value") == Some(&N(1)) {
                                out.push(v)
                            }
                        }
                        _ => {
                            ensure!(&*self.get(&mapped)?.class == OBS, "expected observable");
                            out.extend(self.copy_items(&mapped)?)
                        }
                    }
                    ensure!(out.len() <= self.room(4096), "observable limit");
                }
                out
            }
            _ => bail!("unsupported Rx method {method}"),
        };
        ensure!(items.len() <= self.room(4096), "observable limit");
        self.collection(OBS, items)
    }
}
