{
  config,
  pkgs,
  lib,
  ...
}: let
  dotfilesHome = "${config.home.homeDirectory}/dotfiles";
  preserveEnv = "http_proxy,https_proxy,no_proxy,HTTP_PROXY,HTTPS_PROXY,NO_PROXY"; # sane defaults
in {
  programs = {
    home-manager.enable = true;

    zsh.initContent =
      lib.mkBefore
      # bash
      ''
        # Re-mount persistent Nix store after container restart
        if [ -d "$HOME/.local/share/nix" ] && ! mountpoint -q /nix; then
          sudo mkdir -p /nix
          sudo mount --bind "$HOME/.local/share/nix" /nix
        fi

        # Start nix-daemon if not running (preserving proxy env vars) and wait for socket
        if [ -x /nix/var/nix/profiles/default/bin/nix-daemon ] && ! pgrep -x nix-daemon > /dev/null; then
          sudo --preserve-env=${preserveEnv} \
            /nix/var/nix/profiles/default/bin/nix-daemon >/tmp/nix-daemon.log 2>&1 &
          for _ in $(seq 1 20); do
            [ -S /nix/var/nix/daemon-socket/socket ] && break
            sleep 0.1
          done
        fi

        # Source Nix environment and force daemon mode
        if [ -e '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh' ]; then
          . '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh'
        fi
        export NIX_REMOTE=daemon

         # Start ssh-agent if not already running and persist its socket path
        export SSH_AUTH_SOCK="$HOME/.ssh/ssh-auth-sock"
        if ! ssh-add -l >/dev/null 2>&1; then
          # Exit code 2 means cannot connect to agent (exit code 1 means running, just empty)
          if [ $? -eq 2 ]; then
            rm -f "$SSH_AUTH_SOCK"
            eval "$(ssh-agent -a "$SSH_AUTH_SOCK" -s)" >/dev/null
          fi
        fi

        # Options
        unsetopt autocd
        setopt SHARE_HISTORY # share history between sessions

        # History prefix search
        autoload -U history-search-end # have the cursor placed at the end of the line once you have selected your desired command
        bindkey '^[[A' history-beginning-search-backward
        bindkey '^[[B' history-beginning-search-forward
      '';

    starship.settings = {
      container.disabled = lib.mkForce true;
    };
  };

  nix = {
    settings.experimental-features = ["nix-command" "flakes"];
    package = pkgs.nix;
  };

  imports = [
    ../../modules/home/ai
    ../../modules/home/core

    ../../modules/home/extra-tools/encryption.nix
    ../../modules/home/extra-tools/kubernetes.nix

    ../../modules/home/scripts
  ];

  features = {
    file-manager.image-preview.enable = true;
    kubernetes.minikube.enable = false;
    custom-scripts = {
      enable = true;
      scripts = {
        v = true;
        backup = true;
        byebye = true;
      };
    };
  };

  home = {
    username = "coder";
    homeDirectory = "/home/coder";

    sessionPath = [
      "${config.home.homeDirectory}/bin"
      "${config.home.homeDirectory}/.local/bin"
      "/usr/local/bin"
    ];

    activation.createStateDirs = config.lib.dag.entryAfter ["writeBoundary"] ''
      mkdir -p "${config.home.homeDirectory}/state/backups"
      mkdir -p "${config.home.homeDirectory}/state/notes"
    '';

    sessionVariables = {
      EDITOR = "nvim";
      THEME = "dark";
    };

    shellAliases = {
      # Open frequently modified files in neovim (see also: $HOME/bin/v).
      vd = "cd ${dotfilesHome} && v";

      # Listing things.
      ls = "ls --group-directories-first --color=auto";
      l = "ls -lh";
      ll = "ls -AlhF";
      la = "ls -A";
      lt = "tree -L 2";
      lt3 = "tree -L 3";
      lt4 = "tree -L 4";

      # Nix.
      switch = "nix run home-manager/master -- switch --flake ${dotfilesHome}#coder -b backup";

      # Remove files safely (see: $HOME/bin/byebye).
      brm = "byebye remove";
      bls = "byebye list";
      bfe = "byebye forever";
      rm = "echo \"REMEMBER DECEMBER 2023, MORON?\"; false";
    };
  };

  xdg.userDirs = {
    enable = true;
    createDirectories = true;
    setSessionVariables = true;

    documents = "${config.home.homeDirectory}/state/documents";
    download = "${config.home.homeDirectory}/state/download";
    pictures = "${config.home.homeDirectory}/state/pictures";
    projects = "${config.home.homeDirectory}/state/projects";

    # Unnecessary xdg user directories are set to null.
    desktop = null;
    music = null;
    publicShare = null;
    templates = null;
    videos = null;
  };

  # This value determines the Home Manager release that your
  # configuration is compatible with. This helps avoid breakage
  # when a new Home Manager release introduces backwards
  # incompatible changes.
  #
  # You can update Home Manager without changing this value. See
  # the Home Manager release notes for a list of state version
  # changes in each release.
  home.stateVersion = "24.05";
}
