{
  inputs,
  pkgs,
  ...
}:
{
  # docs-alfred: Go CLIs from the docs-alfred flake.
  #
  # This file only wires the input into the home-manager module. Which
  # binaries a machine gets is decided at the host layer via
  # `modules.devops.docs-alfred.cli.<name>.enable`.
  imports = [ inputs.docs-alfred.homeManagerModules.default ];

  modules.devops.docs-alfred.package =
    inputs.docs-alfred.packages.${pkgs.stdenv.hostPlatform.system}.default;
}
