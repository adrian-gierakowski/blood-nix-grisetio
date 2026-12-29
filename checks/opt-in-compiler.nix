{
  blood,
  lib,
  mkDevShell,
  runCommand,
}: let
  src = ../templates/app;
  app = blood.buildBloodPackage {
    pname = "app";
    version = "0.1.0";
    inherit src;
  };
  shell = mkDevShell {inherit src blood;};
in
  assert lib.isString shell.drvPath;
    runCommand "blood-opt-in-compiler-check" {
      inherit (shell) BLOOD_NIX_SKILL nativeBuildInputs;
    } ''
      export HOME="$TMPDIR/home" BLOOD_OFFLINE=1 BLOOD_TOOLCHAIN=local
      mkdir -p "$HOME"
      cd ${src}
      blood --version | grep -F 'blood ${blood.version} '
      blood-dev --version
      test -s "$BLOOD_NIX_SKILL/SKILL.md"
      test "$(${lib.getExe app})" = 'hello, app'
      touch "$out"
    ''
