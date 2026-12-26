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
  runCommand "blood-opt-in-compiler-check" {
    nativeBuildInputs = shell.nativeBuildInputs;
  } ''
    export HOME="$TMPDIR/home" BLOOD_OFFLINE=1 BLOOD_TOOLCHAIN=local
    mkdir -p "$HOME"
    cd ${src}
    blood --version | grep -F 'blood ${blood.version} '
    blood-dev --version
    test "$(${lib.getExe app})" = 'hello, app'
    touch "$out"
  ''
