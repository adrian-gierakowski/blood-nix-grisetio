{
  armLibc,
  autoPatchelfHook,
  blood,
  patchelf,
  qemu-user,
  release,
  runCommand,
}:
runCommand "blood-diverse-double-compile" {
  nativeBuildInputs = [autoPatchelfHook blood.lld patchelf qemu-user];
  env = {
    BLOOD_CALLS = "off";
    BLOOD_CC = "${blood.cc}/bin/clang";
    BLOOD_DIRECT_LD = "0";
    BLOOD_JOBS = "2";
    BLOOD_OBJ_CACHE = "0";
    BLOOD_OFFLINE = "1";
    BLOOD_STD_STORE = "0";
    BLOOD_THREADS = "2";
    BLOOD_TOOLCHAIN = "local";
    SOURCE_DATE_EPOCH = "0";
  };
} ''
  export HOME="$TMPDIR/home"
  mkdir -p "$HOME" native arm stage
  tar -xf ${release.seedArchive "x86_64-linux"} -C native --no-same-owner blood
  tar -xf ${release.seedArchive "aarch64-linux"} -C arm --no-same-owner blood
  chmod u+w native/blood arm/blood
  autoPatchelf native/blood
  patchelf --set-interpreter ${armLibc}/lib/ld-linux-aarch64.so.1 arm/blood

  work="$PWD"
  qemu_seed() {
    qemu-aarch64 -E LD_LIBRARY_PATH=${armLibc}/lib "$work/arm/blood" "$@"
  }
  "$work/native/blood" --version | grep -F 'blood ${release.seed.version} '
  qemu_seed --version | grep -F 'blood ${release.seed.version} '
  sh ${release.source}/tools/stage-bootstrap-ws.sh "$work/workspace"
  cd workspace
  native_compiler() {
    local stage_name="$1" compiler="$2"
    echo "Building $stage_name"
    time "$compiler" --db "$work/stage/$stage_name.db" build blood.drive.main \
      --target x86_64-unknown-linux-gnu -o "$work/stage/$stage_name"
  }
  native_compiler native-stage1 "$work/native/blood"

  echo "Emitting x86_64 LLVM IR with the AArch64 seed under QEMU"
  time qemu_seed \
    --db "$work/stage/arm-ir.db" build blood.drive.main \
    --target x86_64-unknown-linux-gnu --emit ir -o "$work/ir"
  (
    cd "$work/ir"
    time JOBS=2 CC="$BLOOD_CC" sh ./bootstrap.sh
    install -m755 blood0 "$work/stage/arm-stage1"
  )

  native_compiler native-stage2 "$work/stage/native-stage1"
  native_compiler arm-stage2 "$work/stage/arm-stage1"
  cmp "$work/stage/native-stage2" "$work/stage/arm-stage2"
  sha256sum "$work/stage/native-stage2" | cut -d ' ' -f 1 > "$out"
''
