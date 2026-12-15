use std::{env, path::PathBuf, process::Command};

pub fn build() {
    println!("cargo:rustc-check-cfg=cfg(glitch_gpu)");
    println!("cargo:rerun-if-changed=native_glitch");
    println!("cargo:rerun-if-changed=../tool/prepare_upscale_gpu_glitch.py");
    println!("cargo:rerun-if-changed=../tool/download_build_dependency_glitch.py");
    let target = env::var("TARGET").unwrap();
    if !["android", "apple-darwin", "windows-msvc"]
        .iter()
        .any(|s| target.contains(s))
        || target.starts_with("i686-")
    {
        return;
    }
    let sdk = PathBuf::from(env::var("OUT_DIR").unwrap()).join("upscale-gpu");
    let python = ["python3", "python", "py"]
        .into_iter()
        .find(|name| {
            Command::new(name)
                .arg("--version")
                .output()
                .is_ok_and(|r| r.status.success())
        })
        .expect("Python 3 is required to prepare the Glitch GPU SDK");
    assert!(
        Command::new(python)
            .args(["../tool/prepare_upscale_gpu_glitch.py", &target])
            .arg(&sdk)
            .status()
            .expect("prepare GPU SDK")
            .success(),
        "GPU SDK preparation failed"
    );
    let mut build = cc::Build::new();
    build
        .cpp(true)
        .std("c++17")
        .include(sdk.join("include"))
        .file("native_glitch/upscale_gpu_glitch.cpp");
    if !target.contains("msvc") {
        build.flag("-fno-rtti");
    }
    if target.contains("android") {
        build.cpp_link_stdlib("c++_static");
    }
    build.compile("glitch_upscale_gpu");
    println!(
        "cargo:rustc-link-search=native={}",
        sdk.join("lib").display()
    );
    println!("cargo:rustc-link-lib=static=ncnn");
    println!("cargo:rustc-link-lib=static=glslang");
    if target.contains("apple") {
        println!("cargo:rustc-link-lib=static=openmp");
        println!("cargo:rustc-link-lib=static=MoltenVK");
        println!("cargo:rustc-link-arg=-Wl,-U,___isPlatformVersionAtLeast");
        for name in [
            "Metal",
            "QuartzCore",
            "Foundation",
            "CoreGraphics",
            "IOSurface",
            "IOKit",
            "AppKit",
        ] {
            println!("cargo:rustc-link-lib=framework={name}");
        }
    } else {
        for name in [
            "SPIRV",
            "MachineIndependent",
            "OSDependent",
            "GenericCodeGen",
            "glslang-default-resource-limits",
        ] {
            println!("cargo:rustc-link-lib=static={name}");
        }
        if target.contains("android") {
            for name in ["omp", "c++abi", "unwind"] {
                let output = build
                    .get_compiler()
                    .to_command()
                    .arg(format!("-print-file-name=lib{name}.a"))
                    .output()
                    .unwrap();
                let library = PathBuf::from(String::from_utf8(output.stdout).unwrap().trim());
                assert!(library.is_file(), "Android NDK lib{name}.a was not found");
                std::fs::copy(&library, sdk.join("lib").join(format!("lib{name}.a")))
                    .expect("copy Android runtime archive");
                println!("cargo:rustc-link-lib=static={name}");
            }
            println!("cargo:rustc-link-arg=-Wl,--no-undefined");
            for name in ["android", "jnigraphics", "log", "dl"] {
                println!("cargo:rustc-link-lib={name}");
            }
        }
    }
    println!("cargo:rustc-cfg=glitch_gpu");
}
