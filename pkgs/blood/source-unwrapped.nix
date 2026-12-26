{
  lib,
  autoPatchelfHook,
  cc,
  fallbackPath,
  jq,
  release,
  stdenvNoCC,
  apple-sdk,
}: let
  inherit (stdenvNoCC.hostPlatform) isDarwin isLinux system;
  seedArchive = release.seedArchive system;
  seedPlatform =
    {
      x86_64-linux = "linux-x86_64";
      aarch64-linux = "linux-arm64";
      aarch64-darwin = "macos-arm64";
    }.${
      system
    };
in
  stdenvNoCC.mkDerivation {
    pname = "blood-source-unwrapped";
    inherit (release) version;
    src = release.source;
    strictDeps = true;
    dontFixup = true;
    nativeBuildInputs = lib.optional isLinux autoPatchelfHook ++ lib.optional (release.nightly or false) jq;

    env =
      {
        BLOOD_CALLS = "off";
        BLOOD_CC = "${cc}/bin/clang";
        BLOOD_DIRECT_LD = "0";
        BLOOD_JOBS = "2";
        BLOOD_OBJ_CACHE = "0";
        BLOOD_OFFLINE = "1";
        BLOOD_STD_STORE = "0";
        BLOOD_TOOLCHAIN = "local";
        SOURCE_DATE_EPOCH = "0";
      }
      // lib.optionalAttrs isDarwin {SDKROOT = apple-sdk.sdkroot;};

    buildPhase = ''
      runHook preBuild
      export PATH="$PATH:${fallbackPath}" HOME="$TMPDIR/home"
      mkdir -p "$HOME" "$TMPDIR/seed" "$PWD/staged"
      ${lib.optionalString (release.nightly or false) ''
        seedTag=$(jq -er '.tag' .github/release/seed.json)
        test "$seedTag" = 'v${release.seed.version}'
        seedHash=$(jq -er '.sha256["${seedPlatform}"]' .github/release/seed.json)
        printf '%s  %s\n' "$seedHash" ${seedArchive} | sha256sum --check
      ''}
      tar -xf ${seedArchive} -C "$TMPDIR/seed" --no-same-owner blood
      seed="$TMPDIR/seed/blood"
      chmod u+w "$seed"
      ${lib.optionalString isLinux "autoPatchelf \"$seed\""}
      "$seed" --version | grep -F 'blood ${release.seed.version} '
      sh tools/stage-bootstrap-ws.sh "$TMPDIR/bootstrap"
      staged="$PWD/staged"
      (
        cd "$TMPDIR/bootstrap"
        "$seed" --db "$TMPDIR/compiler-db" build blood.drive.main -o "$staged/blood"
      )
      "$staged/blood" --version | grep -F 'blood ${release.version} '

      mkdir -p "$TMPDIR/bdev/pkg" "$TMPDIR/bdev/apps"
      cp -r std "$TMPDIR/bdev/"
      cp -r pkg/binfmt pkg/tar "$TMPDIR/bdev/pkg/"
      cp -r apps/bdev "$TMPDIR/bdev/apps/"
      echo 'Workspace { members: ["std", "pkg/binfmt", "pkg/tar", "apps/bdev"] }' > "$TMPDIR/bdev/workspace.blood"
      (
        cd "$TMPDIR/bdev"
        "$staged/blood" --db "$TMPDIR/bdev-db" build bdev.main -o "$staged/blood-dev"
      )
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      libexec="$out/libexec/blood"
      mkdir -p "$libexec"
      install -m555 staged/blood staged/blood-dev "$libexec"
      "$libexec/blood" --db "$TMPDIR/std-db" build --std-store "$libexec/std-store"
      test -s "$libexec/std-store/sysroot.k2"
      sh tools/stage-compiler-share.sh --stage --root "$PWD" --version ${release.version} \
        --bdev "$libexec/blood-dev" --share-out "$libexec/share" --readme-out "$libexec/README.md" \
        --epoch "$SOURCE_DATE_EPOCH"
      cp LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt "$libexec/"
      runHook postInstall
    '';
  }
