fn main() {
    let service_name = std::env::var("HELPER_SERVICE_NAME")
        .unwrap_or_else(|_| "FlClashHelperService".to_string());
    println!("cargo:rustc-env=HELPER_SERVICE_NAME={}", service_name);
    println!("cargo:rerun-if-env-changed=HELPER_SERVICE_NAME");
    let unit_name = std::env::var("HELPER_UNIT_NAME")
        .unwrap_or_else(|_| "flclash-helper".to_string());
    println!("cargo:rustc-env=HELPER_UNIT_NAME={}", unit_name);
    println!("cargo:rerun-if-env-changed=HELPER_UNIT_NAME");
    let core_sha256 = std::env::var("CORE_SHA256").unwrap_or_default();
    let core_name = std::env::var("CORE_NAME").unwrap_or_else(|_| "FlClashCore.exe".to_string());
    println!("cargo:rustc-env=CORE_SHA256={}", core_sha256);
    println!("cargo:rustc-env=CORE_NAME={}", core_name);
    println!("cargo:rerun-if-env-changed=CORE_SHA256");
    println!("cargo:rerun-if-env-changed=CORE_NAME");
    // Linux helper socket：每品牌一个（build_config.yaml 的 helper_socket_path），
    // 两个品牌装在同一台机器上不会抢同一个 socket。
    let socket_path = std::env::var("HELPER_SOCKET_PATH")
        .unwrap_or_else(|_| "/run/app-helper/helper.sock".to_string());
    println!("cargo:rustc-env=HELPER_SOCKET_PATH={}", socket_path);
    println!("cargo:rerun-if-env-changed=HELPER_SOCKET_PATH");
}
