{
  blood-skill,
  python3,
  readme,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation {
  pname = "blood-skill-nix-managed";
  inherit (blood-skill) version;
  buildCommand = ''
    mkdir -p "$out"
    cp -r --no-preserve=mode ${blood-skill}/. "$out/"
    chmod u+w "$out/SKILL.md"
    ${python3}/bin/python3 -I -B ${./compose_skill.py} \
      ${blood-skill}/SKILL.md \
      ${./nix-section.md} \
      ${readme} \
      "$out/SKILL.md" \
      "$out/references/nix.md"
  '';
}
