# Aspect: programs-k9s
# Defines jvf.programs.k9s options and platform-specific k9s terminal UI for Kubernetes.
# NixOS/Darwin: k9s package + config via jvf.home + tokyonight skin + homelab config.
let
  # Import default configs as pure data
  defaultSettings = import ./_/settings.nix { };
  clusters = import ./_/clusters.nix { };

  k9sModule =
    { config
    , lib
    , pkgs
    , ...
    }:
    let
      cfg = config.jvf.programs.k9s;
      themeSkin = import ./_/skin.nix config.jvf.theme.colors;

      # Build merged config directory via linkFarm
      yamlFmt = pkgs.formats.yaml { };
      configDir = pkgs.linkFarm "k9s-config" [
        {
          name = "config.yaml";
          path = yamlFmt.generate "config.yaml" { k9s = cfg.settings; };
        }
        {
          name = "aliases.yaml";
          path = yamlFmt.generate "aliases.yaml" { aliases = cfg.aliases; };
        }
        {
          name = "views.yaml";
          path = yamlFmt.generate "views.yaml" { views = cfg.views; };
        }
        {
          name = "skins/tokyonight.yaml";
          path = yamlFmt.generate "tokyonight.yaml" { k9s = cfg.skins.tokyonight; };
        }
        {
          name = "clusters/ze-homelab/ze-homelab/config.yaml";
          path = yamlFmt.generate "homelab-config.yaml" { k9s = clusters.homelab; };
        }
        {
          name = "clusters/ze-oci/ze-oci/config.yaml";
          path = yamlFmt.generate "oci-config.yaml" { k9s = clusters.oci; };
        }
        {
          name = "clusters/agrosmart-eks/agrosmart-eks/config.yaml";
          path = yamlFmt.generate "eks-config.yaml" { k9s = clusters.agrosmartEks; };
        }
      ];
    in
    {
      imports = [ ./options.nix ];

      # Kubeconfig of the Oracle k3s cluster (lab-oci-bk), reached over Tailscale.
      # The shell adds it to KUBECONFIG next to ~/.kube/config.
      sops.secrets.oci_kubeconfig = {
        owner = cfg.username;
        mode = "0600";
        path = "${if pkgs.stdenv.hostPlatform.isDarwin then "/Users" else "/home"}/${cfg.username}/.kube/oci.yaml";
      };

      jvf = {
        programs.k9s = {
          settings = lib.mkDefault defaultSettings.settings;
          aliases = lib.mkDefault defaultSettings.aliases;
          views = lib.mkDefault defaultSettings.views;
          skins = lib.mkDefault {
            tokyonight = themeSkin;
          };
        };
        wrappers.users.${cfg.username}.programs.k9s = {
          packages = [
            cfg.package
          ];
        };
        home.users.${cfg.username}.items = {
          ".config/k9s" = {
            kind = "dir";
            mode = "copy";
            source = configDir;
          };
        };
      };
    };
in
{
  flake.modules.nixos.programs-k9s = k9sModule;
  flake.modules.darwin.programs-k9s = k9sModule;
}
