{
  bproto,
  runCommand,
}:
runCommand "bproto-cli-check" {
  nativeBuildInputs = [bproto];
} ''
  cp ${./fixtures/bproto/message.proto} message.proto
  bproto generate --out generated message.proto
  test -s generated/message.pb.blood
  bproto check --out generated message.proto
  printf '\n' >> generated/message.pb.blood
  status=0
  bproto check --out generated message.proto >check.log 2>&1 || status=$?
  test "$status" = 1
  grep -F 'message.pb.blood: outdated' check.log
  touch "$out"
''
