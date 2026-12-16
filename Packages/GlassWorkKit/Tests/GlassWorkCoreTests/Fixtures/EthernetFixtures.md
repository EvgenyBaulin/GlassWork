# Ethernet fixture provenance

`ifconfig-en0.txt`, `ifconfig-en42.txt` and `ifconfig-en4-inactive.txt` were captured on the development Mac on 2026-12-16 with `/sbin/ifconfig <interface>`.

- en0: connected Wi-Fi; no negotiated Ethernet medium.
- en42: connected Ethernet, 1000baseT, full duplex.
- en4: inactive interface, media none.

Files ending in `-synthetic.txt` are synthetic. Active 100baseTX half-duplex, 2500Base-T and 10GbaseT adapters were unavailable for capture. The selected-medium case exercises the negotiated medium overriding the configured one. They follow the media/status format in macOS `ifconfig(8)` and the captured en42 output. Media names are defined in Apple's [if_media.h](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/net/if_media.h).
