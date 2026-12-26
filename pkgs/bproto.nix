{
  blood,
  lib,
  runCommand,
}: let
  packages = ["pkg/grpc" "pkg/html" "pkg/http" "pkg/proto" "pkg/schedule" "pkg/tls" "pkg/verify"];
  members = ["apps/bproto" "std" "pkg/proto/gen" "pkg/tls/io"] ++ packages;
  src = runCommand "bproto-workspace" {} ''
    mkdir -p "$out/apps" "$out/pkg"
    cd ${blood.source}
    cp -R --no-preserve=mode apps/bproto "$out/apps/"
    cp -R --no-preserve=mode ${lib.escapeShellArgs packages} "$out/pkg/"
    cp -R --no-preserve=mode std "$out/"
    cat > "$out/workspace.blood" <<'BLOOD'
    Workspace {
      members: ${builtins.toJSON members}
    }
    BLOOD
  '';
in
  blood.buildBloodPackage {
    inherit src;
    pname = "bproto";
    inherit (blood) version;
    entry = "bproto.main";
    extraTestFlags = ["apps/bproto/"];
    postInstall = ''
      install -Dm644 -t "$out/share/doc/bproto" \
        ${blood.source}/LICENSE ${blood.source}/THIRD-PARTY-NOTICES.md ${blood.source}/UNICODE-LICENSE.txt
    '';
    meta = {
      description = "Deterministic Protobuf binding generator for Blood";
      license = lib.licenses.mit;
    };
  }
