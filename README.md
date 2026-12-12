# ROS-base (Public OpenWrt 25.12 Base ImageBuilder)

Open-source base ImageBuilder build pipeline for `mediatek_filogic` and `qualcommax_ipq60xx` (OpenWrt 25.12 + Linux 6.12).

- Daily scheduled upstream check at **01:00 CST (UTC 17:00)** via GitHub Actions (`rebuild-base-ib.yml`).
- Automatically skips builds when upstream commits are unchanged; rebuilds and publishes clean standalone ImageBuilder tarballs to Release `base-ib` whenever upstream updates.
