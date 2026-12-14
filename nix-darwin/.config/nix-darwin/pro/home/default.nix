{ pkgs, ... }:

let
  dar-agent = pkgs.writeShellApplication {
    name = "dar-agent";
    runtimeInputs = with pkgs; [ docker git curl ];
    text = builtins.readFile ./scripts/dar-agent.sh;
  };
in
{
  imports = [
    ../../shared/home/base.nix
  ];

  home.username = "pffranco";

  home.packages = with pkgs; [
    fnm
    pre-commit
    glow
    fd
    television
    dar-agent
    zsh-defer
  ];

  programs.zsh.shellAliases = {
    rebuild-pro-system = "sudo darwin-rebuild switch --flake ~/dotfiles/nix-darwin/.config/nix-darwin/pro#pro";
    update-pro-system = "nix flake update && rebuild-pro-system";
    assume = "source assume";
    # oc = "NODE_EXTRA_CA_CERTS="/ruta/a/tu/empresa-ca.pem";
  };

  programs.zsh.initContent = ''
    # Use Homebrew's GNU make instead of macOS's default
    if [ -d /opt/homebrew/opt/make/libexec/gnubin ]; then
      path=(/opt/homebrew/opt/make/libexec/gnubin $path)
    fi
    eval "$(fnm env --use-on-cd)"
    source ${pkgs.zsh-defer}/share/zsh-defer/zsh-defer.plugin.zsh
    zsh-defer eval "$(atuin init zsh)"
  '';

  home.file.".tmux.conf".source = ../../air/home/config/tmux/.tmux.conf;
  home.file.".claude/.mcp.json".source = ./config/claude/.mcp.json;
  home.file.".local/bin/herdr-sessionizer" = {
    source = ./bin/herdr-sessionizer;
    executable = true;
  };
  home.file.".local/bin/herdr-atuin" = {
    source = ./bin/herdr-atuin;
    executable = true;
  };
  xdg.configFile."nvim".source = ../../air/home/config/nvim;
  xdg.configFile."ghostty".source = ../../air/home/config/ghostty;
  xdg.configFile."opencode/opencode.json".source = ./config/opencode/opencode.json;
  xdg.configFile."atuin/config.toml" = {
    source = ./config/atuin/config.toml;
    force = true;
  };
  xdg.configFile."herdr/config.toml" = {
    source = ./config/herdr/config.toml;
    force = true;
  };
}
