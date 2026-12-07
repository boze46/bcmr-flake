{
  description = "Nix flake for bcmr — Better Copy Move Remove (upstream has no flake)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";

    # 上游只提供 Cargo 源码,没有 flake.nix,也不在 nixpkgs 里
    bcmr = {
      url = "github:Bengerthelorf/bcmr";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      bcmr,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # 注意:不要写成 `rec { bcmr = ...; }`。rec 会把属性名 bcmr 带进作用域,
      # 包内的 `src = bcmr` 就指向它自己,求值阶段直接无限递归。
      packages = forAllSystems (
        pkgs:
        let
          bcmrPkg = pkgs.rustPlatform.buildRustPackage {
            pname = "bcmr";
            # 版本号从上游 Cargo.toml 读,跟着 input 自动变
            version = (pkgs.lib.importTOML "${bcmr}/Cargo.toml").package.version;
            src = bcmr;

            # Cargo.lock 内含每个 crate 的 sha256,nix 逐一校验,无需 cargoHash;
            # 上游无 git 依赖,也不需要 outputHashes
            cargoLock.lockFile = "${bcmr}/Cargo.lock";

            # 上游 HEAD 的测试与库 API 脱节,编译不过;二进制本体无恙
            doCheck = false;

            # nixpkgs 26 起 cargo-setup-hook 无条件导出 AWS_LC_SYS_USE_SYSTEM=1
            # (aws-lc-sys>=0.42 只允许链接系统库)。vendored(cargoLock)构建不吃
            # default-crate-overrides,必须自己把 aws-lc 和 pkg-config 摆上,
            # 否则 aws-lc-sys 的 build.rs 直接 panic。依赖链:self_update→rustls→aws-lc-rs。
            nativeBuildInputs = [ pkgs.pkg-config ];
            # 同一个 hook 还导出 ZSTD_SYS_USE_PKG_CONFIG=1
            buildInputs = [
              pkgs.aws-lc
              pkgs.zstd
            ];

            meta = {
              description = "Better cp/mv/rm with progress, resume and BLAKE3 verify";
              homepage = "https://github.com/Bengerthelorf/bcmr";
              license = pkgs.lib.licenses.asl20;
              mainProgram = "bcmr";
              platforms = systems;
            };
          };
        in
        {
          bcmr = bcmrPkg;
          default = bcmrPkg;
        }
      );

      overlays.default = final: prev: {
        bcmr = self.packages.${prev.stdenv.hostPlatform.system}.bcmr;
      };

      # nix run github:boze46/bcmr-flake
      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = "${self.packages.${pkgs.stdenv.hostPlatform.system}.bcmr}/bin/bcmr";
        };
      });

      checks = forAllSystems (pkgs: {
        inherit (self.packages.${pkgs.stdenv.hostPlatform.system}) bcmr;
      });
    };
}
