"""Generate the SmartNIC's LiteEth core with a fixed UDP listen port.

Run from the repository root:
    .venv/bin/python smartnic/scripts/generate_liteeth.py smartnic/liteeth-fit.yaml --output-dir build/liteeth --no-compile
"""

from liteeth import gen


class FixedListenUDPCore(gen.UDPCore):
    def add_raw_port(self, platform, name, port_cfg):
        listen_port = port_cfg["listen_port"]
        users = self.core.udp.crossbar.users
        if not isinstance(listen_port, int) or not 1 <= listen_port <= 65535:
            raise ValueError(f"Invalid UDP listen port for {name}: {listen_port!r}")
        if listen_port in users:
            raise ValueError(f"UDP listen port {listen_port} is already assigned")

        # The standalone generator in our LiteEth version registers the RX
        # filter using the TX destination signal. Keep its stream wiring and
        # rekey the newly added endpoint before the crossbar is finalized.
        super().add_raw_port(platform, name, port_cfg)
        _, endpoint = users.popitem()
        users[listen_port] = endpoint


if __name__ == "__main__":
    gen.UDPCore = FixedListenUDPCore
    gen.main()
