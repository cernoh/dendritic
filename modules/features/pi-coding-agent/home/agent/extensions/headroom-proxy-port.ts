// Wayfinder Relay owns loopback 8787 on NIXPC; Tersio's Headroom helpers default
// to that port. Point Pi (including its child sessions and herdr children) at the
// dedicated Headroom proxy instead. OMP is deliberately left on Tersio's default.
export default function headroomProxyPort() {
  process.env.TERSIO_HEADROOM_PROXY_URL ??= "http://127.0.0.1:8788/";
  process.env.HEADROOM_PORT ??= "8788";
}
