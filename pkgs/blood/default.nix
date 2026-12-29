{
  lib,
  apple-sdk,
  blood-skill ? null,
  callPackage,
  clang,
  git,
  lld,
  release,
  runtimeShell,
  selectBlood,
  stdenvNoCC,
  fromSource ? false,
  allowSelfUpdate ? false,
  updateHint ? "update your blood-nix flake input",
}: let
  inherit (stdenvNoCC.hostPlatform) isDarwin isLinux;
  cc = callPackage ./cc.nix {inherit clang;};
  linker = callPackage ../lld.nix {inherit lld;};
  fallbackPath = lib.makeBinPath ([git linker] ++ lib.optionals isLinux [cc]);
  unwrapped =
    if fromSource
    then callPackage ./source-unwrapped.nix {inherit cc fallbackPath release;}
    else callPackage ./unwrapped.nix {inherit blood-skill fallbackPath release;};
  rawSkill =
    if fromSource
    then
      callPackage ../blood-skill {
        inherit release;
        staged = "${unwrapped}/libexec/blood/share/skill";
      }
    else blood-skill;
  defaultCC = "${cc}/bin/clang";
  defaultSDK = lib.optionalString isDarwin apple-sdk.sdkroot;
  wasmCC =
    if isLinux
    then defaultCC
    else "${clang.cc}/bin/clang";
  selfUpdate =
    if allowSelfUpdate
    then "allowed"
    else "refused";
in
  stdenvNoCC.mkDerivation (finalAttrs: {
    pname =
      if release.nightly or false
      then "blood-nightly"
      else if fromSource
      then "blood-source"
      else "blood";
    inherit (release) version;

    dontUnpack = true;
    dontBuild = true;
    dontFixup = true;

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin"
      ln -s ${unwrapped}/libexec "$out/libexec"
      for program in blood blood-dev; do
        substitute ${./wrapper.sh} "$out/bin/$program" \
          --replace-fail '#!/usr/bin/env bash' '#!${runtimeShell}' \
          --replace-fail '@program@' "$program" \
          --replace-fail '@selfUpdate@' '${selfUpdate}' \
          --replace-fail '@updateHint@' ${lib.escapeShellArg (lib.escapeShellArg updateHint)} \
          --replace-fail '@fallbackPath@' '${fallbackPath}' \
          --replace-fail '@git@' '${git}/bin/git' \
          --replace-fail '@defaultCC@' '${defaultCC}' \
          --replace-fail '@defaultSDK@' '${defaultSDK}' \
          --replace-fail '@wasmCC@' '${wasmCC}' \
          --replace-fail '@libexec@' '${unwrapped}/libexec/blood'
        chmod 0555 "$out/bin/$program"
      done
      runHook postInstall
    '';

    passthru =
      {
        inherit cc rawSkill unwrapped;
        stdStorePath = "libexec/blood/std-store";
        lld = linker;
        inherit (release) commit commitObject oldestPin seed source;
        skill = callPackage ../blood-skill/nix-managed.nix {
          blood-skill = rawSkill;
          readme = ../../README.md;
        };
        buildBloodPackage = callPackage ../build-blood-package {
          inherit selectBlood;
          boundBlood = finalAttrs.finalPackage;
        };
      }
      // lib.optionalAttrs (release ? archive) {
        linuxArchive = release.archive "x86_64-linux";
      };

    meta = {
      description = "Compiler and tools for the Blood programming language";
      homepage = "https://github.com/anomalyco/blood";
      changelog =
        if release.nightly or false
        then "https://github.com/anomalyco/blood/commit/${release.commit}"
        else "https://github.com/anomalyco/blood/releases/tag/v${finalAttrs.version}";
      license = lib.licenses.mit;
      mainProgram = "blood";
      platforms =
        if fromSource
        then builtins.attrNames (release.seed.hashes or {})
        else release.systems;
      sourceProvenance =
        if fromSource
        then [lib.sourceTypes.fromSource]
        else [lib.sourceTypes.binaryNativeCode];
    };
  })
