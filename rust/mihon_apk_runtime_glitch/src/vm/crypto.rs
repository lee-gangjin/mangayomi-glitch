use super::*;
use aes::cipher::{generic_array::GenericArray, BlockDecrypt, BlockEncrypt, KeyInit};
use p256::ecdsa::signature::{Signer, Verifier};
use p256::ecdsa::{Signature, SigningKey, VerifyingKey};
use p256::pkcs8::{DecodePrivateKey, DecodePublicKey, EncodePrivateKey, EncodePublicKey};

const PRIVATE: &str = "Ljava/security/interfaces/ECPrivateKey;";
const PUBLIC: &str = "Ljava/security/interfaces/ECPublicKey;";
const BAD_CURVE: GuestException = GuestException::Raised(
    "Ljava/security/InvalidAlgorithmParameterException;",
    "curve not available",
);
const BAD_EC_KEY: GuestException =
    GuestException::Raised("Ljava/security/InvalidKeyException;", "not a P-256 key");
const BAD_SPEC: GuestException = GuestException::Raised(
    "Ljava/security/spec/InvalidKeySpecException;",
    "not an encoded P-256 key",
);
const BAD_SIGNATURE: GuestException = GuestException::Raised(
    "Ljava/security/SignatureException;",
    "signature not initialized or malformed",
);

const NO_ALGORITHM: GuestException = GuestException::Raised(
    "Ljava/security/NoSuchAlgorithmException;",
    "algorithm not available",
);
const BAD_KEY: GuestException = GuestException::Raised(
    "Ljava/security/InvalidKeyException;",
    "invalid AES key length",
);
const BAD_IV: GuestException = GuestException::Raised(
    "Ljava/security/InvalidAlgorithmParameterException;",
    "wrong IV length",
);
const BAD_BLOCK: GuestException = GuestException::Raised(
    "Ljavax/crypto/IllegalBlockSizeException;",
    "data is not a multiple of the block length",
);
const BAD_PADDING: GuestException =
    GuestException::Raised("Ljavax/crypto/BadPaddingException;", "bad padding");

const BAD_TAG: GuestException = GuestException::Raised(
    "Ljavax/crypto/AEADBadTagException;",
    "mac check in GCM failed",
);

enum Aes {
    Short(aes::Aes128),
    Middle(aes::Aes192),
    Long(aes::Aes256),
}
impl Aes {
    fn new(key: &[u8]) -> Result<Self> {
        Ok(match key.len() {
            16 => Self::Short(aes::Aes128::new(key.into())),
            24 => Self::Middle(aes::Aes192::new(key.into())),
            32 => Self::Long(aes::Aes256::new(key.into())),
            _ => bail!(BAD_KEY),
        })
    }
    fn block(&self, block: &mut [u8; 16], encrypt: bool) {
        let block = GenericArray::from_mut_slice(block);
        match (self, encrypt) {
            (Self::Short(k), true) => k.encrypt_block(block),
            (Self::Short(k), false) => k.decrypt_block(block),
            (Self::Middle(k), true) => k.encrypt_block(block),
            (Self::Middle(k), false) => k.decrypt_block(block),
            (Self::Long(k), true) => k.encrypt_block(block),
            (Self::Long(k), false) => k.decrypt_block(block),
        }
    }
    /// Galois/Counter mode of NIST SP 800-38D: the answer carries the tag
    /// at its end, and a wrong tag is the platform's `AEADBadTagException`.
    fn gcm(
        &self,
        encrypt: bool,
        iv: &[u8],
        aad: &[u8],
        tag_len: usize,
        mut data: Vec<u8>,
    ) -> Result<Vec<u8>> {
        ensure!((12..=16).contains(&tag_len) && !iv.is_empty(), BAD_IV);
        let mut zero = [0u8; 16];
        self.block(&mut zero, true);
        let h = u128::from_be_bytes(zero);
        let hash = |parts: &[&[u8]], lens: u128| {
            let mut y = 0u128;
            let mut fold = |x: u128| {
                let (mut z, mut v) = (0u128, h);
                for bit in (0..128).rev() {
                    if (y ^ x) >> bit & 1 == 1 {
                        z ^= v;
                    }
                    v = (v >> 1) ^ if v & 1 == 1 { 0xe1 << 120 } else { 0 };
                }
                y = z;
            };
            for part in parts {
                for chunk in part.chunks(16) {
                    let mut block = [0u8; 16];
                    block[..chunk.len()].copy_from_slice(chunk);
                    fold(u128::from_be_bytes(block));
                }
            }
            fold(lens);
            y
        };
        let first = match iv.len() {
            12 => u128::from_be_bytes(std::array::from_fn(|i| *iv.get(i).unwrap_or(&0))) | 1,
            n => hash(&[iv], n as u128 * 8),
        };
        let next =
            |counter: u128| counter & !0xffff_ffff | (counter as u32).wrapping_add(1) as u128;
        let mut tag = [0u8; 16];
        if !encrypt {
            ensure!(data.len() >= tag_len, BAD_TAG);
            tag[..tag_len].copy_from_slice(&data.split_off(data.len() - tag_len)[..]);
        }
        let lens = |data: &[u8]| ((aad.len() as u128 * 8) << 64) | (data.len() as u128 * 8);
        let sealed = |data: &[u8]| {
            let mut mask = first.to_be_bytes();
            self.block(&mut mask, true);
            (hash(&[aad, data], lens(data)) ^ u128::from_be_bytes(mask)).to_be_bytes()
        };
        if !encrypt {
            let differ = sealed(&data)[..tag_len]
                .iter()
                .zip(&tag)
                .fold(0, |d, (a, b)| d | (a ^ b));
            ensure!(differ == 0, BAD_TAG);
        }
        let mut counter = next(first);
        for part in data.chunks_mut(16) {
            let mut stream = counter.to_be_bytes();
            self.block(&mut stream, true);
            part.iter_mut().zip(stream).for_each(|(b, s)| *b ^= s);
            counter = next(counter);
        }
        if encrypt {
            let tag = sealed(&data);
            data.extend_from_slice(&tag[..tag_len]);
        }
        Ok(data)
    }
    fn run(
        &self,
        mode: &str,
        padded: bool,
        encrypt: bool,
        iv: [u8; 16],
        mut data: Vec<u8>,
    ) -> Result<Vec<u8>> {
        if mode == "CTR" {
            let mut counter = u128::from_be_bytes(iv);
            for part in data.chunks_mut(16) {
                let mut stream = counter.to_be_bytes();
                self.block(&mut stream, true);
                part.iter_mut().zip(stream).for_each(|(b, s)| *b ^= s);
                counter = counter.wrapping_add(1);
            }
            return Ok(data);
        }
        if padded && encrypt {
            let fill = 16 - data.len() % 16;
            data.resize(data.len() + fill, fill as u8);
        }
        let (blocks, rest) = data.as_chunks_mut::<16>();
        ensure!(rest.is_empty(), BAD_BLOCK);
        let mut last = iv;
        for block in blocks {
            let before = *block;
            if mode == "CBC" && encrypt {
                block.iter_mut().zip(last).for_each(|(b, l)| *b ^= l);
            }
            self.block(block, encrypt);
            if mode == "CBC" && !encrypt {
                block.iter_mut().zip(last).for_each(|(b, l)| *b ^= l);
            }
            last = if encrypt { *block } else { before };
        }
        if padded && !encrypt && !data.is_empty() {
            let fill = data[data.len() - 1] as usize;
            ensure!(
                (1..=16).contains(&fill)
                    && data[data.len() - fill..]
                        .iter()
                        .all(|b| *b as usize == fill),
                BAD_PADDING
            );
            data.truncate(data.len() - fill);
        }
        Ok(data)
    }
}

pub(crate) fn hmac_sha256(key: &[u8], data: &[u8]) -> [u8; 32] {
    use sha2::{Digest, Sha256};
    let mut block = [0u8; 64];
    if key.len() > 64 {
        block[..32].copy_from_slice(&Sha256::digest(key))
    } else {
        block[..key.len()].copy_from_slice(key)
    }
    let inner = Sha256::new()
        .chain_update(block.map(|b| b ^ 0x36))
        .chain_update(data)
        .finalize();
    let outer = Sha256::new()
        .chain_update(block.map(|b| b ^ 0x5c))
        .chain_update(inner);
    outer.finalize().into()
}

impl Vm<'_> {
    pub(crate) fn byte_part(&self, array: &V, range: &[V]) -> Result<Vec<u8>> {
        let mut items = &self.get(array)?.items[..];
        if let [N(start), N(len)] = range {
            let from = items.get(usize::try_from(*start)?..);
            items = from
                .and_then(|items| items.get(..usize::try_from(*len).ok()?))
                .context("byte range")?;
        }
        items.iter().map(|b| Ok(b.num()? as u8)).collect()
    }
    pub(crate) fn byte_array(&mut self, class: &str, bytes: &[u8]) -> Result<V> {
        let items = bytes.iter().map(|b| N(*b as i8 as i64)).collect();
        self.collection(class, items)
    }
    fn signing_key(&self, key: &V) -> Result<SigningKey> {
        ensure!(&*self.get(key)?.class == PRIVATE, BAD_EC_KEY);
        Ok(SigningKey::from_slice(&self.byte_part(key, &[])?).map_err(|_| BAD_EC_KEY)?)
    }
    fn verifying_key(&self, key: &V) -> Result<VerifyingKey> {
        ensure!(&*self.get(key)?.class == PUBLIC, BAD_EC_KEY);
        Ok(VerifyingKey::from_sec1_bytes(&self.byte_part(key, &[])?).map_err(|_| BAD_EC_KEY)?)
    }
    fn public_key(&mut self, key: &VerifyingKey) -> Result<V> {
        self.byte_array(PUBLIC, key.to_encoded_point(false).as_bytes())
    }
    /// What an initialised cipher makes of these bytes.
    pub(crate) fn cipher_run(&mut self, r: &V, data: Vec<u8>) -> Result<Vec<u8>> {
        self.tick(data.len() / 64, "cipher budget")?;
        let key = Aes::new(&self.byte_part(self.field(r, "key", "cipher key")?, &[])?)?;
        let encrypt = self.field(r, "encrypt", "cipher")? == &N(1);
        if self.field(r, "mode", "cipher")?.text()? == "GCM" {
            let iv = self.byte_part(self.field(r, "iv", "cipher")?, &[])?;
            let aad = match self.nullable(r, "aad")? {
                N(_) => Vec::new(),
                aad => self.byte_part(&aad, &[])?,
            };
            let bits = self.field(r, "tag", "cipher")?.num()?;
            return key.gcm(encrypt, &iv, &aad, usize::try_from(bits)? / 8, data);
        }
        let iv = match self.field(r, "iv", "cipher")? {
            N(_) => [0; 16],
            iv => self.byte_part(iv, &[])?.try_into().map_err(|_| BAD_IV)?,
        };
        key.run(
            self.field(r, "mode", "cipher")?.text()?,
            self.field(r, "padded", "cipher")? == &N(1),
            encrypt,
            iv,
            data,
        )
    }
    pub(super) fn crypto(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            // shortcut: elliptic-curve keys on P-256 with SHA256withECDSA; add
            // another curve, digest or RSA when a package asks for one.
            ("Ljava/security/spec/ECGenParameterSpec;", "<init>", [r, S(name)]) => {
                self.set(r, "name", S(name.clone()))?
            }
            ("Ljava/security/spec/ECGenParameterSpec;", "getName", [r]) => {
                return Ok(self.field(r, "name", "curve name")?.clone());
            }
            (
                "Ljava/security/KeyPairGenerator;" | "Ljava/security/KeyFactory;",
                "getInstance",
                [S(name), ..],
            ) => {
                ensure!(name.eq_ignore_ascii_case("EC"), NO_ALGORITHM);
                return self.alloc(class);
            }
            ("Ljava/security/KeyPairGenerator;", "initialize", [_, N(256), ..]) => (),
            ("Ljava/security/KeyPairGenerator;", "initialize", [_, spec @ R(_), ..]) => {
                let curve = self
                    .get(spec)?
                    .fields
                    .get("name")
                    .and_then(|v| v.text().ok());
                let known = ["secp256r1", "prime256v1", "P-256"];
                ensure!(
                    curve.is_some_and(|c| known.iter().any(|k| c.eq_ignore_ascii_case(k))),
                    BAD_CURVE
                );
            }
            ("Ljava/security/KeyPairGenerator;", "generateKeyPair" | "genKeyPair", [_]) => {
                let key = loop {
                    let mut secret = [0; 32];
                    getrandom::fill(&mut secret)
                        .map_err(|_| anyhow::anyhow!("random unavailable"))?;
                    // A draw outside the curve's order is thrown away, not reduced.
                    if let Ok(key) = SigningKey::from_slice(&secret) {
                        break key;
                    }
                };
                let private = self.byte_array(PRIVATE, &key.to_bytes())?;
                let public = self.public_key(key.verifying_key())?;
                let pair = self.object("Ljava/security/KeyPair;", "private", private)?;
                self.set(&pair, "public", public)?;
                return Ok(pair);
            }
            ("Ljava/security/KeyPair;", "getPrivate", [r]) => {
                return Ok(self.field(r, "private", "key pair")?.clone());
            }
            ("Ljava/security/KeyPair;", "getPublic", [r]) => {
                return Ok(self.field(r, "public", "key pair")?.clone());
            }
            (_, "getEncoded", [r]) if &*self.get(r)?.class == PRIVATE => {
                let der = p256::SecretKey::from(self.signing_key(r)?).to_pkcs8_der();
                let der = der.map_err(|_| BAD_EC_KEY)?;
                return self.byte_array("[B", der.as_bytes());
            }
            (_, "getEncoded", [r]) if &*self.get(r)?.class == PUBLIC => {
                let der = p256::PublicKey::from(self.verifying_key(r)?).to_public_key_der();
                return self.byte_array("[B", der.map_err(|_| BAD_EC_KEY)?.as_bytes());
            }
            (_, "getAlgorithm", [r]) if [PRIVATE, PUBLIC].contains(&&*self.get(r)?.class) => {
                return Ok(S("EC".into()));
            }
            (_, "getFormat", [r]) if [PRIVATE, PUBLIC].contains(&&*self.get(r)?.class) => {
                let private = &*self.get(r)?.class == PRIVATE;
                return Ok(S(if private { "PKCS#8" } else { "X.509" }.into()));
            }
            (PUBLIC, "getW", [r]) => {
                let point = self.verifying_key(r)?.to_encoded_point(false);
                let (x, y) = (point.x().context("point")?, point.y().context("point")?);
                let mut parts = Vec::new();
                for part in [x, y] {
                    let zeros = part.iter().take_while(|b| **b == 0).count();
                    parts.push(self.byte_array("Ljava/math/BigInteger;", &part[zeros..])?);
                }
                return self.collection("Ljava/security/spec/ECPoint;", parts);
            }
            ("Ljava/security/spec/ECPoint;", "getAffineX" | "getAffineY", [r]) => {
                let at = (&*m.name == "getAffineY") as usize;
                return Ok(self.get(r)?.items.get(at).context("point")?.clone());
            }
            (
                "Ljava/security/spec/PKCS8EncodedKeySpec;"
                | "Ljava/security/spec/X509EncodedKeySpec;",
                "<init>",
                [r, bytes],
            ) => self.edit(r)?.items = self.copy_items(bytes)?,
            (
                "Ljava/security/spec/PKCS8EncodedKeySpec;"
                | "Ljava/security/spec/X509EncodedKeySpec;"
                | "Ljava/security/spec/EncodedKeySpec;",
                "getEncoded",
                [r],
            ) => {
                let bytes = self.copy_items(r)?;
                return self.collection("[B", bytes);
            }
            ("Ljava/security/KeyFactory;", "generatePrivate", [_, spec]) => {
                let pkcs8 = &*self.get(spec)?.class == "Ljava/security/spec/PKCS8EncodedKeySpec;";
                ensure!(pkcs8, BAD_SPEC);
                let key = SigningKey::from_pkcs8_der(&self.byte_part(spec, &[])?);
                return self.byte_array(PRIVATE, &key.map_err(|_| BAD_SPEC)?.to_bytes());
            }
            ("Ljava/security/KeyFactory;", "generatePublic", [_, spec]) => {
                let x509 = &*self.get(spec)?.class == "Ljava/security/spec/X509EncodedKeySpec;";
                ensure!(x509, BAD_SPEC);
                let key = VerifyingKey::from_public_key_der(&self.byte_part(spec, &[])?);
                return self.public_key(&key.map_err(|_| BAD_SPEC)?);
            }
            ("Ljava/security/Signature;", "getInstance", [S(name), ..]) => {
                ensure!(name.eq_ignore_ascii_case("SHA256withECDSA"), NO_ALGORITHM);
                return self.alloc(class);
            }
            ("Ljava/security/Signature;", "initSign", [r, key, ..]) => {
                self.signing_key(key)?;
                self.set(r, "key", key.clone())?;
                self.edit(r)?.items.clear();
            }
            ("Ljava/security/Signature;", "initVerify", [r, key]) => {
                self.verifying_key(key)?;
                self.set(r, "key", key.clone())?;
                self.edit(r)?.items.clear();
            }
            ("Ljava/security/Signature;", "update", [r, bytes, range @ ..]) => {
                let more = self.byte_part(bytes, range)?;
                self.spend(more.len() * std::mem::size_of::<V>(), "signature budget")?;
                let more = more.into_iter().map(|b| N(b as i8 as i64));
                self.edit(r)?.items.extend(more);
            }
            ("Ljava/security/Signature;", "sign", [r]) => {
                let key = self.get(r)?.fields.get("key").ok_or(BAD_SIGNATURE)?;
                let key = self.signing_key(key).map_err(|_| BAD_SIGNATURE)?;
                let data = self.byte_part(r, &[])?;
                self.tick(data.len() / 64, "signature budget")?;
                self.edit(r)?.items.clear();
                let signature: Signature = key.sign(&data);
                return self.byte_array("[B", signature.to_der().as_bytes());
            }
            ("Ljava/security/Signature;", "verify", [r, signature]) => {
                let key = self.get(r)?.fields.get("key").ok_or(BAD_SIGNATURE)?;
                let key = self.verifying_key(key).map_err(|_| BAD_SIGNATURE)?;
                let data = self.byte_part(r, &[])?;
                self.tick(data.len() / 64, "signature budget")?;
                self.edit(r)?.items.clear();
                let signature = Signature::from_der(&self.byte_part(signature, &[])?);
                let signature = signature.map_err(|_| BAD_SIGNATURE)?;
                return Ok(N(key.verify(&data, &signature).is_ok() as i64));
            }
            ("Ljavax/crypto/spec/SecretKeySpec;", "<init>", [r, key, S(_)]) => {
                self.edit(r)?.items = self.copy_items(key)?;
            }
            ("Ljavax/crypto/spec/SecretKeySpec;", "getEncoded", [r]) => {
                let key = self.copy_items(r)?;
                return self.collection("[B", key);
            }
            ("Ljavax/crypto/Mac;", "getInstance", [S(name)]) => {
                ensure!(name.eq_ignore_ascii_case("HmacSHA256"), NO_ALGORITHM);
                return self.alloc(class);
            }
            ("Ljavax/crypto/Mac;", "init", [r, key]) => {
                self.edit(r)?.items = self.copy_items(key)?;
            }
            ("Ljavax/crypto/Mac;", "doFinal", [r, data]) => {
                let key = self.byte_part(r, &[])?;
                let sum = hmac_sha256(&key, &self.byte_part(data, &[])?);
                let sum = sum.into_iter().map(|b| N(b as i8 as i64)).collect();
                return self.collection("[B", sum);
            }
            ("Ljavax/crypto/spec/IvParameterSpec;", "<init>", [r, bytes, range @ ..]) => {
                let bytes = self.byte_part(bytes, range)?;
                self.edit(r)?.items = bytes.into_iter().map(|b| N(b as i8 as i64)).collect();
            }
            ("Ljavax/crypto/spec/GCMParameterSpec;", "<init>", [r, N(bits), bytes, range @ ..]) => {
                let bytes = self.byte_part(bytes, range)?;
                self.edit(r)?.items = bytes.into_iter().map(|b| N(b as i8 as i64)).collect();
                self.set(r, "tag", N(*bits))?;
            }
            ("Ljavax/crypto/spec/GCMParameterSpec;", "getTLen", [r]) => {
                return Ok(self.field(r, "tag", "tag length")?.clone());
            }
            (
                "Ljavax/crypto/spec/IvParameterSpec;" | "Ljavax/crypto/spec/GCMParameterSpec;",
                "getIV",
                [r],
            ) => {
                let iv = self.copy_items(r)?;
                return self.collection("[B", iv);
            }
            ("Ljavax/crypto/Cipher;", "updateAAD", [r, bytes, range @ ..]) => {
                let more = self.byte_part(bytes, range)?;
                let mut aad = match self.nullable(r, "aad")? {
                    N(_) => Vec::new(),
                    aad => self.byte_part(&aad, &[])?,
                };
                aad.extend(more);
                let aad = self.byte_array("[B", &aad)?;
                self.set(r, "aad", aad)?;
            }
            ("Ljavax/crypto/Cipher;", "getInstance", [S(name), ..]) => {
                let name = name.to_ascii_uppercase();
                let (mode, padding) = match name.split('/').collect::<Vec<_>>()[..] {
                    ["AES"] => ("ECB", "PKCS5PADDING"),
                    ["AES", mode @ ("ECB" | "CBC" | "CTR" | "GCM"), padding] => (mode, padding),
                    _ => bail!(NO_ALGORITHM),
                };
                let padded = match padding {
                    "PKCS5PADDING" | "PKCS7PADDING" => 1,
                    "NOPADDING" => 0,
                    _ => bail!(NO_ALGORITHM),
                };
                let cipher = self.object(class, "mode", S(mode.into()))?;
                self.set(&cipher, "padded", N(padded))?;
                return Ok(cipher);
            }
            ("Ljavax/crypto/Cipher;", "init", [r, N(operation @ (1 | 2)), key, iv @ ..]) => {
                Aes::new(&self.byte_part(key, &[])?)?;
                let iv = match iv {
                    [iv @ R(_)] => iv.clone(),
                    _ => N(0),
                };
                match self.field(r, "mode", "cipher")?.text()? {
                    "ECB" => {}
                    "GCM" => {
                        ensure!(iv != N(0), BAD_IV);
                        let tag = match self.nullable(&iv, "tag")? {
                            N(0) => N(128),
                            tag => tag,
                        };
                        self.set(r, "tag", tag)?;
                        self.set(r, "aad", N(0))?;
                    }
                    _ => ensure!(iv != N(0) && self.get(&iv)?.items.len() == 16, BAD_IV),
                }
                self.set(r, "encrypt", N((*operation == 1) as i64))?;
                self.set(r, "key", key.clone())?;
                self.set(r, "iv", iv)?;
            }
            ("Ljavax/crypto/Cipher;", "doFinal", [r, bytes, range @ ..]) => {
                let data = self.byte_part(bytes, range)?;
                self.spend(
                    (data.len() + 16) * std::mem::size_of::<V>(),
                    "cipher budget",
                )?;
                let data = self.cipher_run(r, data)?;
                return self.byte_array("[B", &data);
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
