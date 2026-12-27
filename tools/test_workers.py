"""Проверка настоящих локальных процессов без игры и внешних ресурсов."""

import socket
import struct
import sys
import time
from contextlib import ExitStack
from pathlib import Path

from paths import DEMO, ROOT

kit = Path(sys.argv[1]) if __name__ == "__main__" and len(sys.argv) > 1 else ROOT
sys.path.insert(0, str(kit / "platforms/standalone"))
from workers import MAX_INPUT, MAX_REPLY, Profile, Session, Workers, packet, receive

BOARD = bytes((2, 2, 0, 1, 2))


def connect(stack, farm, key):
    connection = stack.enter_context(
        socket.create_connection(farm.server_address, timeout=5)
    )
    stream = stack.enter_context(connection.makefile("rb"))
    connection.sendall(key[:7])
    connection.sendall(key[7:] + BOARD)
    return connection, stream


def closed(stream):
    try:
        assert stream.read(1) == b"", "Ожидался закрытый канал"
    except ConnectionResetError:
        pass


def wait_count(farm, count):
    until = time.monotonic() + 5
    while time.monotonic() < until:
        with farm.lock:
            if len(farm.children) == count:
                return
        time.sleep(0.02)
    raise RuntimeError("Исполнитель не освободил место")


def test():
    binary = DEMO.read_bytes()
    resources = {1: bytes(range(256)), 7: b""}
    profile = Profile(binary, resources)
    assert (
        Profile(binary, dict(reversed(list(resources.items())))).identity
        == profile.identity
    )
    assert Profile(binary, {1: resources[1]}).identity != profile.identity
    with ExitStack() as stack:
        with Workers(profile, 2) as farm:
            _, rejected = connect(stack, farm, b"!" * 64)
            closed(rejected)
            assert farm.started == 0
            a, first = connect(stack, farm, farm.token)
            b, second = connect(stack, farm, farm.token)
            assert receive(first, MAX_REPLY) == receive(second, MAX_REPLY) == b"B"
            _, full = connect(stack, farm, farm.token)
            closed(full)
            assert farm.started == 2
            # Режим кодирования отличается. Сигнатуры, вывод и порядок шагов совпадают.
            for n in range(1, 5):
                a.sendall(packet(struct.pack("<IB", n, 5)))
                b.sendall(packet(struct.pack("<IB", n, 0)))
                original, repeat = receive(first, MAX_REPLY), receive(second, MAX_REPLY)
                assert (
                    original.startswith(repeat) and len(original) > len(repeat) > 256000
                )
                assert struct.unpack_from("<cI", original) == (b"F", n)
            a.sendall(struct.pack("<I", MAX_INPUT + 1))
            closed(first)
            wait_count(farm, 1)
            c, third = connect(stack, farm, farm.token)
            assert receive(third, MAX_REPLY) == b"B"
            c.sendall(packet(b""))
            closed(third)
            wait_count(farm, 1)

            class Stalled(Session):
                step_timeout = 0.2

                def exchange(self, data):
                    # Имитируем молчащий процесс на настоящем канале stdout.
                    return receive(self.child.stdout, MAX_REPLY)

            farm.RequestHandlerClass = Stalled
            blocked, stalled = connect(stack, farm, farm.token)
            assert receive(stalled, MAX_REPLY) == b"B"
            blocked.sendall(packet(struct.pack("<IB", 1, 0)))
            closed(stalled)
            wait_count(farm, 1)
            b.sendall(packet(struct.pack("<IB", 5, 0)))
            assert receive(second, MAX_REPLY)[:5] == struct.pack("<cI", b"F", 5)
            # Закрываем службу с оставшимся в паузе, но подключённым клиентом.
            child = next(iter(farm.children))
        assert not farm.children and child.poll() is not None
        closed(second)
    with ExitStack() as stack:
        farm = stack.enter_context(Workers(profile, 2, recover=True))
        a, reference = connect(stack, farm, farm.token)
        assert receive(reference, 9) == b"B"
        b, restored = connect(stack, farm, farm.token)
        assert receive(restored, 9) == b"B"
        for n in range(1, 73):
            if n == 70:
                assert farm.checkpoints == 2
                with farm.lock:
                    failed = next(
                        proc
                        for proc, session in farm.children.items()
                        if session.request.getpeername() == b.getsockname()
                    )
                    failed.kill()
                failed.wait(timeout=5)
            cmd = packet(struct.pack("<IBHBBIIII", n, 0, 18, n % 8, 0, 0, 0, 0, 0))
            a.sendall(cmd)
            b.sendall(cmd)
            assert receive(reference, MAX_REPLY) == receive(restored, MAX_REPLY)
        assert farm.started == 3 and farm.recovered == 1
    print(
        "Процессы LuaJIT, квоты, зависание, выход в паузе и восстановление с повтором ввода проверены"
    )


if __name__ == "__main__":
    test()
