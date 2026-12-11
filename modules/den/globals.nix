# `globals` as a typed option on den's shared entity schema.
#
# Before this module the values lived in a flake-parts `options.globals` of type
# `attrs` — no shape checking, and invisible to den aspects (they could only
# reach it through specialArgs).
#
# Now:
#   * the SHAPE is a submodule (typos and missing keys fail at eval),
#   * every entity (host / user / home) inherits it via `den.schema.conf`,
#     so an aspect can simply take `{ globals, ... }` from its context,
#   * the VALUES still come from lib/globals.nix (single source).
#
# NixOS/Home-Manager modules keep receiving `globals` through specialArgs; that
# path reads the same file, so there is no second source of truth.
{ lib, ... }:
let
  values = import ../../lib/globals.nix;

  sshKey = lib.types.strMatching "ssh-(ed25519|rsa|dss) .*";

  globalsType = lib.types.submodule {
    options = {
      models = lib.mkOption {
        description = "Gateway model ids shared by claude/codex/worktrunk.";
        type = lib.types.submodule {
          options = {
            dsf = lib.mkOption { type = lib.types.str; };
            glm = lib.mkOption { type = lib.types.str; };
            gpt = lib.mkOption { type = lib.types.str; };
          };
        };
      };

      llmGateway = lib.mkOption {
        description = "LLM gateway origin (no path).";
        type = lib.types.str;
      };

      identity = lib.mkOption {
        description = "Fleet-wide human identity; per-host differences live in meta.nix.";
        type = lib.types.submodule {
          options = {
            user = lib.mkOption {
              type = lib.types.submodule {
                options = {
                  username = lib.mkOption { type = lib.types.str; };
                  mail = lib.mkOption { type = lib.types.str; };
                };
              };
            };
            time = lib.mkOption {
              type = lib.types.submodule {
                options.timeZone = lib.mkOption { type = lib.types.str; };
              };
            };
            editor = lib.mkOption {
              type = lib.types.submodule {
                options = {
                  command = lib.mkOption { type = lib.types.str; };
                  desktopEntry = lib.mkOption { type = lib.types.str; };
                  lazygitPreset = lib.mkOption { type = lib.types.str; };
                };
              };
            };
          };
        };
      };

      networking = lib.mkOption {
        description = "Fleet-wide resolver list.";
        type = lib.types.submodule {
          options.nameservers = lib.mkOption { type = lib.types.listOf lib.types.str; };
        };
      };

      tailnet = lib.mkOption {
        description = "Known non-host tailnet devices (phones, tablets, ...).";
        type = lib.types.submodule {
          options.knownDevices = lib.mkOption {
            type = lib.types.listOf (
              lib.types.submodule {
                options = {
                  name = lib.mkOption { type = lib.types.str; };
                  owner = lib.mkOption {
                    type = lib.types.nullOr lib.types.str;
                    default = null;
                  };
                  note = lib.mkOption {
                    type = lib.types.nullOr lib.types.str;
                    default = null;
                  };
                };
              }
            );
            default = [ ];
          };
        };
        default = { };
      };

      auth = lib.mkOption {
        description = "Fleet-wide trusted SSH keys.";
        type = lib.types.submodule {
          options = {
            adminKeys = lib.mkOption { type = lib.types.listOf sshKey; };
            deployKeys = lib.mkOption { type = lib.types.listOf sshKey; };
          };
        };
      };
    };
  };
in
{
  den.schema.conf.options.globals = lib.mkOption {
    description = "Cross-host shared configuration that is not host identity metadata.";
    type = globalsType;
    default = values;
  };
}
