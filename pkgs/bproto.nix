{
  blood,
  runCommand,
}: let
  members = [
    "apps/bproto"
    "pkg/grpc"
    "pkg/html"
    "pkg/http"
    "pkg/proto"
    "pkg/proto/gen"
    "pkg/schedule"
    "pkg/tls"
    "pkg/tls/io"
    "pkg/verify"
    "std"
  ];
  src = runCommand "bproto-workspace" {} ''
    mkdir "$out"
    cd ${blood.source}
    cp -R --parents ${toString members} "$out"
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
    extraTestFlags = ["apps/bproto"];
    meta.description = "Deterministic Protobuf binding generator for Blood";
  }
