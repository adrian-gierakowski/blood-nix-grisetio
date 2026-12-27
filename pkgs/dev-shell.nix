{
  lib,
  callPackage,
  clang,
  git,
  mkShellNoCC,
  python3,
  selectBlood,
  stdenvNoCC,
  tree-sitter-blood,
  writeShellScript,
  writeText,
  offlineDeps ? callPackage ./build-blood-package/offline-deps.nix {},
}: {
  src ? null,
  blood ? null,
  lockFile ? null,
  toolchain ? null,
  allowOldToolchain ? false,
  fromSource ? false,
  seedDeps ? true,
  pkgCache ? null,
  packages ? [],
  shellHook ? "",
  passthru ? {},
  ...
} @ args: let
  inherit (import ./lock.nix {inherit lib;}) isLocal officialUrl projectManifests readLock;

  compiler = selectBlood {inherit allowOldToolchain blood fromSource lockFile src toolchain;};

  lock = readLock {inherit lockFile src;};
  fromAnotherRelease = dep: dep.url == officialUrl && lib.hasPrefix "refs/tags/v" dep.ref && dep.ref != "refs/tags/v${compiler.version}";
  isSeedable = isLocal src && lock != null && lock.deps != [] && !lib.any fromAnotherRelease lock.deps;
  lockedDeps = offlineDeps (import ./build-blood-package/deps-attrs.nix (args // args.env or {})
    // {
      inherit compiler lock;
      name = "blood-dev-shell-deps";
      src = projectManifests src;
      installLock = lib.optionalString (lockFile != null) ''
        install -m644 ${writeText "package.lock" (builtins.readFile lock.file)} package.lock
      '';
      allowRefusal = true;
    });
  attempt = builtins.tryEval (
    if isSeedable
    then
      builtins.addErrorContext "while getting the packages in ${toString lock.file} for mkDevShell. To open the shell without them, set `seedDeps = false`."
      (builtins.seq lockedDeps.drvPath lockedDeps)
    else null
  );
  bloodDeps =
    if !seedDeps
    then null
    else if pkgCache != null && toString pkgCache != ""
    then pkgCache
    else if attempt.success
    then attempt.value
    else null;
  cacheLayout =
    if lib.versionAtLeast compiler.version "0.0.23"
    then "v1"
    else "flat";
  workspaceParser = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [../checks/grammars.py ./workspace_membership.py];
  };
  parserPython = python3.withPackages (ps: [ps.tree-sitter]);
  workspaceMembership = writeShellScript "blood-workspace-membership" ''
    export PYTHONPATH=${workspaceParser}/checks
    exec ${lib.getExe parserPython} -s -B ${workspaceParser}/pkgs/workspace_membership.py ${tree-sitter-blood} "$@"
  '';
in
  mkShellNoCC (
    {BLOOD_NIX_SKILL = compiler.skill;}
    // removeAttrs args ["allowOldToolchain" "blood" "fromSource" "lockFile" "pkgCache" "seedDeps" "src" "toolchain"]
    // {
      packages =
        [compiler (compiler.lld or (callPackage ./lld.nix {})) git]
        ++ lib.optionals stdenvNoCC.hostPlatform.isLinux [clang]
        ++ packages;
      shellHook =
        lib.optionalString (bloodDeps != null) ''
          bash ${./seed-package-cache.sh} ${lib.escapeShellArg "${bloodDeps}"} ${lib.escapeShellArg "${bloodDeps.refusal or "/dev/null"}"} ${cacheLayout}${lib.optionalString (cacheLayout == "v1") " ${workspaceMembership}"} || echo "mkDevShell: could not fill Blood's package cache. Run \`blood pkg fetch\`." >&2
        ''
        + shellHook;
      passthru =
        {
          inherit bloodDeps;
          blood = compiler;
        }
        // passthru;
    }
  )
