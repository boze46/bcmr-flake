# bcmr-flake

[BCMR](https://github.com/Bengerthelorf/bcmr)（Better Copy Move Remove）的 Nix flake。上游只发布 Cargo 源码和预编译二进制，没有 `flake.nix`，也不在 nixpkgs 里；这个仓库把它包成可直接安装的 package + overlay。

## 用法

### 直接安装

```bash
nix profile install github:boze46/bcmr-flake
```

### 临时运行

```bash
nix run github:boze46/bcmr-flake -- --version
```

### 作为 flake input（推荐,随 `nix flake update` 升级）

```nix
{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    bcmr-flake.url = "github:boze46/bcmr-flake";
    # 可选:让本仓 nixpkgs 与主配置一致,避免求值两份 nixpkgs。
    # 代价是本机哈希与 CI 不同,吃不到 Cachix 缓存(详见「缓存」一节)。
    # bcmr-flake.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { nixpkgs, bcmr-flake, ... }: {
    # 方式一:overlay
    # nixpkgs.overlays = [ bcmr-flake.overlays.default ];
    # 之后用 pkgs.bcmr

    # 方式二:直接用 package
    # home.packages = [ bcmr-flake.packages.${system}.bcmr ];
  };
}
```

```bash
nix flake update bcmr-flake   # 升级 bcmr 本体和 nixpkgs 锁定
```

### Home Manager 模块

```nix
{
  homeConfigurations.boze = home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      ./home.nix
      bcmr-flake.homeModules.default
    ];
  };

  # 在 home.nix 或任意模块里:
  programs.bcmr = {
    enable = true;
    enableZshIntegration = true;   # cp/mv/rm 包装 + 补全,构建期固化,不每次 fork
    zshIntegration.prefix = "";    # "" = 接管 cp/mv/rm;null = 上游默认 bcp/bmv/brm;"b" = bcp/bmv/brm
  };
}
```

选项:

| 选项 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `programs.bcmr.enable` | bool | `false` | 安装 bcmr |
| `programs.bcmr.package` | package | 本 flake 的包 | 可换成自己 build 的版本 |
| `programs.bcmr.enableZshIntegration` | bool | `false` | 生成并 source zsh 集成 |
| `programs.bcmr.zshIntegration.prefix` | `nullOr str` | `null` | 传给 `bcmr init --cmd`,即包装前缀 |

## 构建细节

- 版本号从上游 `Cargo.toml` 读，不需要手改。
- 用 `cargoLock.lockFile` 逐 crate 校验，不需要 `cargoHash`，上游也没有 git 依赖。
- `doCheck = false`：上游 HEAD 的测试代码与库 API 脱节，编译不过；二进制本体正常，验证交给上游 CI。
- nixpkgs 26 起 `cargo-setup-hook` 无条件导出 `AWS_LC_SYS_USE_SYSTEM=1` 和 `ZSTD_SYS_USE_PKG_CONFIG=1`。vendored 构建不吃 `default-crate-overrides`，所以这里显式加了 `aws-lc`、`zstd`、`pkg-config`，否则 `aws-lc-sys` 的 `build.rs` 会 panic。依赖链：`self_update → rustls → aws-lc-rs`。

## 缓存

CI 构建产物推到公共 Cachix 缓存 `bcmr-flake`，其他机器直接下载，不用本地编译。

```ini
extra-substituters = https://bcmr-flake.cachix.org
extra-trusted-public-keys = bcmr-flake.cachix.org-1:ENdH++zow3mTbbjPrAFRu98pX32RRaHlJOHk1eQ7G+A=
```

或者用 `cachix use bcmr-flake` 自动写入。

注意：缓存按 derivation 哈希命中，跟着本仓 `flake.lock` 的 nixpkgs 走。消费方如果覆盖 nixpkgs（例如 `inputs.bcmr-flake.inputs.nixpkgs.follows = "nixpkgs"`），本地会用另一份 nixpkgs 求值，哈希不同 → 不会命中缓存。要吃到缓存就别覆盖 nixpkgs。

## 平台

`x86_64-linux`、`aarch64-linux`、`x86_64-darwin`、`aarch64-darwin`。CI 在 Ubuntu 与 macOS 上构建并跑 `bcmr --version`。

## 维护

```bash
nix flake update             # 同时追 nixpkgs 与上游 bcmr
nix flake update bcmr        # 只追上游
nix build .#default          # 本地验证
```

CI 每周一自动构建一次，上游改动导致构建失败会直接在 Actions 里暴露。

上游版权：Apache-2.0，见 [Bengerthelorf/bcmr](https://github.com/Bengerthelorf/bcmr)。
