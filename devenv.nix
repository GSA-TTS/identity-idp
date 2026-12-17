{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:

let
  pkgs-unstable = import inputs.nixpkgs-unstable { system = pkgs.stdenv.system; config.allowUnfree = true; };
  # google-chrome has no aarch64-linux build; fall back to chromium there.
  chromeBrowser =
    if pkgs.stdenv.hostPlatform.isLinux && pkgs.stdenv.hostPlatform.isAarch64
    then pkgs-unstable.chromium
    else pkgs-unstable.google-chrome;
  chromeBinary =
    if pkgs.stdenv.hostPlatform.isLinux && pkgs.stdenv.hostPlatform.isAarch64
    then "${chromeBrowser}/bin/chromium"
    else "${chromeBrowser}/bin/google-chrome-stable";
in
{
  packages = with pkgs; [
    aws-iam-authenticator
    aws-vault
    awscli
    detect-secrets
    git
    gnumake
    jq
    libyaml
    openssl
    pkgs-unstable.chromedriver
    chromeBrowser
    ssm-session-manager-plugin
    yubikey-manager
    zlib
  ];

  languages = {
    ruby = {
      enable = true;
      bundler.enable = true;
      versionFile = ./.ruby-version;
    };
    javascript = {
      enable = true;
      # Match .nvmrc. nodejs_22 bundles npm; nodejs-slim cannot be overridden with enableNpm.
      package = pkgs-unstable.nodejs_22;
      npm.enable = false;
    };
  };

  enterShell = ''
    # Conflicts with bundler
    export RUBYLIB=
  '';

  tasks = {
    "ruby:install_gems" = {
      exec = "bundle install";
      status = "bundle check";
      before = [ "devenv:enterShell" ];
    };
  };

  services = {
    postgres = {
      enable = true;
      package = pkgs.postgresql_16;
      listen_addresses = "127.0.0.1";
    };
    redis = {
      enable = true;
    };
  };

  # Mirrors the Procfile. `make run-devenv` (devenv up) supervises these along
  # with postgres and redis, and writes one log file per process to log/dev/.
  processes = let
    logTo = name: { log_location = "${config.devenv.root}/log/dev/${name}.log"; };
    needsData = {
      depends_on = {
        postgres.condition = "process_healthy";
        redis.condition = "process_healthy";
      };
    };
  in {
    web = {
      exec = "WEBPACK_PORT=\${WEBPACK_PORT:-3035} bundle exec rackup config.ru --port \${PORT:-3000} --host \${HOST:-localhost}";
      process-compose = logTo "web" // needsData;
    };
    worker = {
      exec = "bundle exec good_job start";
      process-compose = logTo "worker" // needsData;
    };
    js = {
      exec = "WEBPACK_PORT=\${WEBPACK_PORT:-3035} ORIGIN_PORT=\${ORIGIN_PORT:-3000} npm exec webpack -- --watch";
      process-compose = logTo "js";
    };
    css = {
      exec = "npm run watch:css";
      process-compose = logTo "css";
    };
  };

  dotenv.enable = true;

  env = {
    AWS_VAULT_KEYCHAIN_NAME = "login";
    AWS_VAULT_PROMPT = "ykman";
    NIX_GOOGLE_CHROME = chromeBinary;
  };

  git-hooks.hooks = {
    detect-secrets = {
      enable = true;
      name = "detect-secrets";
      description = "Detects high entropy strings that are likely to be passwords.";
      entry = "detect-secrets-hook";
      language = "python";
      args = [
        "--baseline"
        ".secrets.baseline"
      ];
    };
  };
}
