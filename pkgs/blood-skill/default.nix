{
  lib,
  callPackage,
  stdenvNoCC,
  release ? callPackage ../release.nix {},
  staged ? null,
}: let
  inherit (stdenvNoCC.hostPlatform) system;
  archiveSystem =
    if lib.elem system release.systems
    then system
    else "x86_64-linux";
  unpackSkill =
    if staged != null
    then ''cp -r "$src/." "$out/"''
    else ''tar -xzf "$src" -C "$out" --no-same-owner --strip-components=2 share/skill'';
in
  stdenvNoCC.mkDerivation {
    pname = "blood-skill";
    inherit (release) version;
    src =
      if staged != null
      then staged
      else release.archive archiveSystem;

    buildCommand = ''
      mkdir -p "$out"
      ${unpackSkill}
      test -s "$out/SKILL.md"
    '';

    meta = {
      description = "Agent skill for writing, testing and shipping Blood code";
      homepage = "https://github.com/anomalyco/blood";
      license = lib.licenses.mit;
      platforms = lib.platforms.all;
    };
  }
