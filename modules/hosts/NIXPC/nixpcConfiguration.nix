{
        self,
        inputs,
        ...
}:
{
        flake.nixosModules.nixpcConfiguration =
                {
                        lib,
                        config,
                        pkgs,
                        ...
                }:
                {
                        networking.hostName = "NIXPC";

                        # This machine's MangoWM facts (outputs, GPU env, monitor binds, gaps);
                        # the mango feature holds the settings both hosts share (issue #245).
                        dendritic.mango = import ./_mango-settings.nix;

                        # Kernel: `linuxPackages_latest` is a channel, not a version pin — it
                        # resolves to the newest kernel series inside the pinned nixpkgs (7.2.10
                        # at the 2026-10-14 pin) and moves on its own whenever the flake's
                        # nixpkgs input moves. Nothing here needs hand-editing; only the lock
                        # does, via `nix flake update`.
                        boot.kernelPackages = pkgs.linuxPackages_latest;
                        # NVIDIA userspace driver. A per-host fact, so it lives here rather than
                        # in system/drivers/nvidia.nix, which stays host-agnostic (its header
                        # says so and records what the wiki does and does not require).
                        #
                        # `latest` was chosen on 2026-10-14 to move this box off the 595
                        # production branch and onto NVIDIA's new-feature branch, whose
                        # user-visible gain here is VK_NV_low_latency2 revision 3 (latency and
                        # stutter under Proton's VKD3D-Proton). At the 2026-10-14 pin `latest`
                        # resolves to 615.78.08; `production`/`stable` are 595.104.02.
                        #
                        # It is a compound, not a branch and not a version pin: nixpkgs defines
                        # `latest = selectHighestVersion production new_feature`, so this box
                        # re-points on its own whenever the flake's nixpkgs input advances
                        # new_feature. Name `new_feature` instead to hold the branch steady, or
                        # `production` to return to 595.x.
                        #
                        # Two known driver-side defects, recorded in
                        # artifacts/dawnwalker-crash-report.html, carried over from the 595
                        # branch and not verified fixed on 615 — vkd3d-proton refusing the
                        # title's WaveSize(64) compute shaders (`Required WaveSize range
                        # [64, 64], but supported range is [32, 32]` then `Failed to create
                        # Vulkan compute pipeline, hr 0x80070057`) and the libnvidia-gpucomp
                        # compile spin seen on 2026-10-14. The abort and the freeze were fixed on
                        # the Steam-overlay side, not here. The roll-back below 595 remains
                        # `nvidiaPackages.legacy_580` (580.178.04).
                        hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.latest;
                        # Register qemu-aarch64 via binfmt_misc so NIXPC can build ASAHI
                        # (aarch64-linux) derivations locally; cross builds run foreign
                        # fixup binaries under emulation.
                        boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
                        # btrfs userspace support for the endeavouros data disk (sdc2, Windows
                        # target — entry stays until the Windows installer takes the disk).
                        boot.supportedFilesystems.btrfs = true;
                        environment.systemPackages = with pkgs; [
                                btrfs-progs
                                # BitTorrent client (Qt front end). NIXPC-only; the shared desktop
                                # bundle stays without it.
                                transmission_4-qt
                                persepolis
                        ];
                        # Spare SATA data disks, pinned by stable path. nofail keeps boot green
                        # if a disk is absent or unmountable.
                        #
                        # 2026-10-13 (issue #274, Phase 4): both disks are btrfs with zstd now.
                        # sdb1 (data2) was the last ext4 volume; wiped and restored from
                        # MIGRATION-CARRY/data-sdb-orig. Both btrfs filesystems use the new
                        # mkfs.btrfs block-group-tree default, which util-linux 2.42.3 blkid
                        # cannot probe (no TYPE, no by-uuid/by-partuuid symlinks), so both
                        # entries pin /dev/disk/by-id WWN paths (udev-built, blkid-independent).
                        #
                        # STORAGE CONTRACT — the data disk is SMR, so it holds disposable data only.
                        # The 2 TB volume (wwn-0x5000c500dcd3ea90) is a Seagate BarraCuda
                        # ST2000DM008, which smartd itself classifies as "Seagate BarraCuda 3.5
                        # (SMR)". When the drive rewrites a shingled band it can ack a write it
                        # never persists. Under btrfs that destroyed the filesystem: on 2026-12-02
                        # 22:11 the kernel aborted a transaction ("parent transid verify failed ...
                        # wanted 24099 found 23745" on mirror 1 and mirror 2, superblock generation
                        # 24099) and forced the mount read-only, while `btrfs device stats` showed 0
                        # io/corruption errors, `smartctl` reported PASSED with 0 reallocated, 0
                        # pending and 0 uncorrectable sectors, and no ATA error was ever logged.
                        # Every Steam title installed there died with it (ETS2, Deadlock, Dead by
                        # Daylight, CS2) — which is what a game crash on this host usually is.
                        #
                        # The volume was therefore re-created as ext4 on 2026-12-02 and carries only
                        # re-obtainable data: the Steam library, game archives and the ~/Downloads
                        # landing zone. ext4 survives this drive because its metadata lives in fixed
                        # tables and a ring journal instead of a written-in-place CoW tree; it is
                        # still not a guarantee, so nothing irreplaceable belongs here. Personal
                        # work (repos, unpushed commits) was rescued to the NVMe during the repair and
                        # is back here now: the 2026-12-03 parity check reported nothing missing, and the
                        # rescue directory was deleted afterwards. Do not re-create this volume as
                        # btrfs, and do not read SMART PASSED as evidence that it is intact.
                        #
                        # The CMR 1 TB disk (wwn-0x5000c500c53d51b7, ST1000DM010) is deliberately NOT
                        # mounted: it is reserved for a future Windows installation, which wants the
                        # bare disk. Its old EndeavourOS btrfs volume (fsid c6c7f349-…) is still on
                        # sda2 and reads a clean superblock — the 2026-11-13 note that called it
                        # "unreadable" was the sdX letter swap, not a dead disk. Windows will
                        # overwrite it.
                        fileSystems = {
                                # DISABLED 2026-11-13: device WWN wwn-0x5000c500e5f021d1 is not
                                # present in /dev/disk/by-id — the disk is gone/dead. Mount would fail.
                                # "/mnt/2tb-storage" = {
                                #   device = "/dev/disk/by-id/wwn-0x5000c500e5f021d1-part1";
                                #   fsType = "btrfs";
                                #   options = [ "compress=zstd" "noatime" "nofail" ];
                                # };
                                # data1 is pinned by WWN rather than by-uuid, unlike every other entry
                                # here. Reason (2026-10-13, issue #274): btrfs' block-group-tree default
                                # left util-linux 2.42.3 blkid unable to probe the partition (no TYPE, no
                                # by-uuid/by-partuuid symlinks). The volume is ext4 since 2026-12-02, so
                                # blkid can read it again, but the WWN path stays: it is built by udev
                                # from the drive's burned-in ID, immune to the sdX letter reordering
                                # this host actually does (the disks swapped sda<->sdb between the live
                                # ISO and first boot).
                                "/mnt/2tb-ext4" = {
                                        device = "/dev/disk/by-id/wwn-0x5000c500dcd3ea90-part1";
                                        fsType = "ext4";
                                        # No compress= (ext4 has none) and no discard: TRIM on shingled
                                        # media buys nothing and costs band rewrites.
                                        options = [
                                                "noatime"
                                                "nofail"
                                        ];
                                };
                        };
                        # The data disk is re-creatable — its top level is not tracked anywhere,
                        # so declare the two directories the home symlink and Steam expect.
                        # systemd-tmpfiles-setup runs after local-fs.target, i.e. after the
                        # mount above; without them `~/Downloads` dangles after a re-format
                        # and Steam has no path to re-add as a library.
                        systemd.tmpfiles.rules = [
                                # mke2fs leaves the filesystem root root-owned, so without this
                                # the volume is un-writable for the user home symlink and Steam
                                # after any re-format (hit on 2026-12-03: `mv` -> Permission
                                # denied creating /mnt/2tb-ext4/accel).
                                "d /mnt/2tb-ext4 0755 ${config.dendritic.userName} users -"
                                "d /mnt/2tb-ext4/Downloads 0755 ${config.dendritic.userName} users -"
                                "d /mnt/2tb-ext4/SteamLibrary 0755 ${config.dendritic.userName} users -"
                        ];
                        # Those rules only reach the data disk if the mount exists first. On the
                        # 2026-12-03 08:43 boot systemd-tmpfiles-setup ran before
                        # mnt-2tb\x2dext4.mount, so both directories were created on the root
                        # filesystem under the empty mount point and the mount then hid them.
                        # Wants+After rather than RequiresMountsFor keeps nofail semantics: an
                        # absent disk must not fail systemd-tmpfiles-setup, it just writes them
                        # to / again.
                        systemd.services.systemd-tmpfiles-setup = {
                                wants = [ "mnt-2tb\\x2dext4.mount" ];
                                after = [ "mnt-2tb\\x2dext4.mount" ];
                        };
                        # Host-specific HM features; the shared homeManager module contributes
                        # nvf + omp, and `imports` concatenates across modules.
                        home-manager.users.${config.dendritic.userName} =
                                { config, ... }:
                                {
                                        imports = with self.homeManagerModules; [
                                                dux
                                                ghostty
                                                nixpcDesktop
                                                brave
                                                prismlauncher
                                                easyeffects
                                                vesktop
                                        ];
                                        # Easy access to the SATA data disks mounted above: home-dir
                                        # symlinks for shell/yazi, plus GTK bookmarks so Thunar and GTK
                                        # file pickers list the mounts at top level. mkOutOfStoreSymlink
                                        # keeps them plain symlinks (no store copy of the disk contents).
                                        home.file = {
                                                # "2tb-storage".source = config.lib.file.mkOutOfStoreSymlink "/mnt/2tb-storage";  # disabled: disk gone
                                                "2tb-ext4".source = config.lib.file.mkOutOfStoreSymlink "/mnt/2tb-ext4";
                                                # Downloads is the landing zone for multi-GB archives (transmission,
                                                # persepolis, browser: the 2026-09 Trash held a 49 GiB .7z). Keep it
                                                # off the NVMe so one download cannot fill /. An absent data disk
                                                # leaves a dangling symlink, which fails loudly instead of silently
                                                # refilling the root filesystem. The real directory must be removed
                                                # before the first switch — home-manager will not clobber it.
                                                "Downloads".source = config.lib.file.mkOutOfStoreSymlink "/mnt/2tb-ext4/Downloads";
                                        };
                                        xdg.configFile."gtk-3.0/bookmarks".text = ''
                                                # file:///mnt/2tb-storage 2tb-storage
                                                file:///mnt/2tb-ext4 2tb-ext4
                                        '';
                                };
                };
}
