{ pkgs, ... }:

{
  imports = [
    ./ralph.nix
  ];
  home.stateVersion = "24.05";
  home.enableNixpkgsReleaseCheck = false;

  home.packages = with pkgs; [
    (writeShellScriptBin "rex" ''
      exec "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" "$@"
    '')
    ripgrep
    zoxide
    tree-sitter
    neovim
    bat
    fzf
    tmux
    lazygit
    carapace
    starship
  ];

  programs.tmux = {
    enable = true;
    mouse = true;

    plugins = with pkgs.tmuxPlugins; [
      tmux-sessionx
      tmux-floax
    ];
  };

  programs.zsh = {
    enable = true;

    completionInit = ''
      autoload -U compinit
      if [[ -n ''${ZDOTDIR:-$HOME}/.zcompdump(#qN.mh+24) ]]; then
        compinit
      else
        compinit -C
      fi
    '';

    shellAliases = {
      ll = "ls -lah";
      vim = "nvim";
      v = "nvim";
      tmux-sessionizer = "~/.local/bin/tmux-sessionizer";
      smart-sessionizer = "~/.local/bin/smart-sessionizer";
      lg = "lazygit";
    };

    initContent = ''
      zmodload zsh/zprof

      source ~/.zsh_profile

      if [[ -z "$SSH_AUTH_SOCK" ]]; then
        export SSH_AUTH_SOCK="$HOME/.ssh/agent.sock"

        if ! ssh-add -l >/dev/null 2>&1; then
          rm -f "$SSH_AUTH_SOCK"
          ssh-agent -a "$SSH_AUTH_SOCK" >/dev/null
        fi
      fi

      bindkey -s '^f' "smart-sessionizer\n"

      function cl() {
        if (( $# == 0 )); then
          echo "Uso: cl <prompt>" >&2
          return 1
        fi

        nohup claude -p "$*" --permission-mode acceptEdits &
      }

      function __load_carapace() {
        source <(carapace _carapace zsh)
        precmd_functions=(''${precmd_functions:#__load_carapace})
      }
      precmd_functions+=(__load_carapace)
    '';
  };

  programs.starship.enable = true;

  programs.zoxide.enable = true;

  programs.carapace = {
    enable = true;
    enableZshIntegration = false;
  };

  home.file.".claude/skills/interview-me/SKILL.md".source =
    ../files/claude/skills/interview-me/SKILL.md;
  home.file.".claude/skills/prd-to-plan/SKILL.md".source =
    ../files/claude/skills/prd-to-plan/SKILL.md;
  home.file.".claude/skills/write-a-prd/SKILL.md".source =
    ../files/claude/skills/write-a-prd/SKILL.md;
  home.file.".claude/skills/start-issue/SKILL.md".source =
    ../files/claude/skills/start-issue/SKILL.md;
  home.file.".claude/skills/prd-to-json/SKILL.md".source =
    ../files/claude/skills/prd-to-json/SKILL.md;
  home.file.".claude/skills/triage/SKILL.md".source =
    ../files/claude/skills/triage/SKILL.md;
  home.file.".claude/skills/triage/AGENT-BRIEF.md".source =
    ../files/claude/skills/triage/AGENT-BRIEF.md;
  home.file.".claude/skills/triage/OUT-OF-SCOPE.md".source =
    ../files/claude/skills/triage/OUT-OF-SCOPE.md;
  home.file.".claude/skills/dar-agent/SKILL.md".source =
    ../files/claude/skills/dar-agent/SKILL.md;
  home.file.".claude/skills/open-day/SKILL.md".source =
    ../files/claude/skills/open-day/SKILL.md;
  home.file.".claude/skills/open-day/references/vault-conventions.md".source =
    ../files/claude/skills/open-day/references/vault-conventions.md;
  home.file.".claude/skills/end-day/SKILL.md".source =
    ../files/claude/skills/end-day/SKILL.md;
  home.file.".claude/skills/end-day/references/vault-conventions.md".source =
    ../files/claude/skills/end-day/references/vault-conventions.md;
  home.file.".claude/settings.json".source =
    ../files/claude/settings.json;
  home.file.".claude/CLAUDE.md".source =
    ../files/claude/CLAUDE.md;
  home.file.".claude/skills/teach/SKILL.md".source =
    ../files/claude/skills/teach/SKILL.md;
  home.file.".claude/skills/teach/GLOSSARY-FORMAT.md".source =
    ../files/claude/skills/teach/GLOSSARY-FORMAT.md;
  home.file.".claude/skills/teach/LEARNING-FORMAT.md".source =
    ../files/claude/skills/teach/LEARNING-RECORD-FORMAT.md;
  home.file.".claude/skills/teach/MISSION-RECORD-FORMAT.md".source =
    ../files/claude/skills/teach/MISSION-FORMAT.md;
  home.file.".claude/skills/teach/RESOURCES-FORMAT.md".source =
    ../files/claude/skills/teach/RESOURCES-FORMAT.md;
  home.file.".claude/skills/new-pr/SKILL.md".source =
    ../files/claude/skills/new-pr/SKILL.md;
  home.file.".claude/skills/resolve-comments/SKILL.md".source =
    ../files/claude/skills/resolve-comments/SKILL.md;
  home.file.".claude/skills/review-branch/SKILL.md".source =
    ../files/claude/skills/review-branch/SKILL.md;
  home.file.".claude/skills/tuicr/SKILL.md".source =
    ../files/claude/skills/tuicr/SKILL.md;
  home.file.".claude/skills/tuicr/tuicr-wrapper-herdr.sh".source =
    ../files/claude/skills/tuicr/tuicr-wrapper-herdr.sh;
  xdg.configFile."rex/init.lua" = {
    source = ../files/rex/init.lua;
    force = true;
  };
  xdg.configFile."television/config.toml".source = ../files/television/config.toml;
  xdg.configFile."television/cable/formulas.toml".source = ../files/television/cable/formulas.toml;
  xdg.configFile."television/cable/casks.toml".source = ../files/television/cable/casks.toml;
}
