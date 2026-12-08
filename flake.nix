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

      # Home Manager 模块:programs.bcmr.enable / enableZshIntegration / zshIntegration.cmd
      homeModules.default =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.programs.bcmr;

          # --cmd 带可选值:不传时上游给 bcp/bmv/brm;传空串才是接管 cp/mv/rm。
          # --suffix 必须和 --cmd 同时出现,所以有 suffix 时强制带上 cmd(null 视为 "")。
          cmdArgs =
            if cfg.zshIntegration.cmd == null && cfg.zshIntegration.suffix == null then
              [ ]
            else
              [
                "--cmd"
                (if cfg.zshIntegration.cmd == null then "" else cfg.zshIntegration.cmd)
              ]
              ++ lib.optionals (cfg.zshIntegration.suffix != null) [
                "--suffix"
                cfg.zshIntegration.suffix
              ];

          # 和 dotfiles 里 zoxide/starship 的做法一致:init 输出构建期固化成
          # store 文件,开 shell 只 source,省掉每次 fork+exec。
          initZsh = pkgs.runCommand "bcmr-init-zsh" { } ''
            HOME=$TMPDIR ${lib.getExe cfg.package} init zsh ${lib.escapeShellArgs cmdArgs} > $out
          '';
        in
        {
          options.programs.bcmr = {
            enable = lib.mkEnableOption "bcmr (Better Copy Move Remove)";

            package = lib.mkOption {
              type = lib.types.package;
              default = self.packages.${pkgs.stdenv.hostPlatform.system}.bcmr;
              defaultText = lib.literalExpression "bcmr-flake.packages.${pkgs.system}.bcmr";
              description = "要使用的 bcmr 包。";
            };

            enableZshIntegration = lib.mkEnableOption "zsh 集成(cp/mv/rm 包装与补全)";

            zshIntegration = {
              cmd = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                example = "";
                description = ''
                  传给 `bcmr init --cmd` 的包装前缀。`null` 不传该参数,上游默认
                  生成 bcp/bmv/brm;空串 `""` 接管原生 cp/mv/rm;`"b"` 生成
                  bcp/bmv/brm。
                '';
              };

              suffix = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                example = "x";
                description = ''
                  传给 `bcmr init --suffix` 的包装后缀,例如 `"x"` 生成
                  cpx/mvx/rmx。上游要求它与 `--cmd` 同时出现,单独设置时按
                  `--cmd ""` 处理。
                '';
              };
            };
          };

          config = lib.mkIf cfg.enable {
            home.packages = [ cfg.package ];

            # 1100:在 zim 的 compinit(560)之后能注册补全,又早于 shellAliases(1500),
            # 别名表仍可覆盖这里的定义。
            programs.zsh.initContent = lib.mkIf cfg.enableZshIntegration (
              lib.mkOrder 1100 ''
                source ${initZsh}
              ''
            );
          };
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
