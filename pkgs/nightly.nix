{
  lib,
  callPackage,
  fetchFromGitHub,
  pins,
  releases,
  selectBlood,
}: let
  pin = lib.importJSON ./nightly.json;
  seedRelease = releases.${pin.seedVersion};
  release = {
    inherit (pin) version commitObject;
    inherit (seedRelease) oldestPin systems;
    nightly = true;
    commit = pin.rev;
    seed = {
      version = pin.seedVersion;
      hashes = lib.mapAttrs (_: platform: platform.hash) pins.releases.${pin.seedVersion}.platforms;
    };
    seedArchive = seedRelease.archive;
    source = fetchFromGitHub {
      owner = "anomalyco";
      repo = "blood";
      inherit (pin) rev;
      hash = pin.sourceHash;
    };
  };
  blood-skill = callPackage ./blood-skill {inherit release;};
in
  callPackage ./blood {
    inherit blood-skill release selectBlood;
    fromSource = true;
  }
