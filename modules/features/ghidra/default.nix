# ghidra feature -- the Ghidra reverse-engineering suite, plus the one
# environment variable that makes it usable by other tools.
#
# Installing the package is not enough. REA (rea-agents) drives Ghidra's headless
# analyser as its native analysis provider, and it resolves that install from
# GHIDRA_INSTALL_DIR: with the variable unset the provider reports
# `not_configured`, every other provider is either absent or refuses the target
# format, and the agent is left with no engine at all -- it can open an artifact
# and introspect it, but cannot decompile or search it. That was this host's
# state until 2026-11-29.
#
# The store path in the variable is deliberate and safe here, unlike a
# hand-written one: it is part of the system closure, so it cannot be garbage
# collected out from under a booted generation.
#
# JAVA_HOME is the second half, and the one that is easy to miss because Ghidra
# does not need it. nixpkgs wraps support/launch.sh as a makeCWrapper binary that
# prepends the JDK to PATH itself, so `analyzeHeadless` runs on a host with no
# `java` anywhere -- but REA spawns `java` from its own process environment for
# the provider readiness probe, fails with `java: spawn java ENOENT`, and rejects
# the whole Ghidra provider with `provider_unavailable` on every native call. Set
# it to pkgs.jdk25, not pkgs.openjdk: openjdk is 21 and REA requires a 64-bit full
# JDK 25 or newer. It arrives on the same login/PAM channel as
# GHIDRA_INSTALL_DIR, so it lands in a new login session rather than on reload.
{ ... }:
{
  flake.nixosModules.ghidra =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.ghidra ];

      # REA wants an extracted Ghidra 12.x release directory containing
      # support/analyzeHeadless and Ghidra/application.properties. The nixpkgs
      # layout is $out/lib/ghidra and has both.
      environment.variables.GHIDRA_INSTALL_DIR = "${pkgs.ghidra}/lib/ghidra";

      # The JDK the Ghidra wrapper already injects, named so REA's own `java`
      # probe resolves. REA accepts the package root and normalises it to its
      # lib/openjdk. A store path is safe for the same closure reason above.
      environment.variables.JAVA_HOME = "${pkgs.jdk25}";
    };
}
