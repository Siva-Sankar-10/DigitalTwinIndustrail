import hashlib
from types import SimpleNamespace

from app.services import endpoint_collector as collector


def test_hash_executable_returns_sha256(tmp_path):
    executable = tmp_path / "sample.exe"
    executable.write_bytes(b"twinguard-test")

    digest, status = collector._hash_executable(str(executable))

    assert digest == hashlib.sha256(b"twinguard-test").hexdigest()
    assert status == "hashed"


def test_hash_cache_reuses_unchanged_file(tmp_path):
    executable = tmp_path / "cached.exe"
    executable.write_bytes(b"unchanged")

    first_hash, first_status = collector._hash_executable(str(executable))
    second_hash, second_status = collector._hash_executable(
        str(executable),
        allow_new_hash=False,
    )

    assert first_status == "hashed"
    assert second_status == "cached"
    assert first_hash == second_hash


def test_large_file_is_not_hashed(tmp_path):
    executable = tmp_path / "large.exe"
    executable.write_bytes(b"x" * 2048)

    digest, status = collector._hash_executable(
        str(executable),
        max_file_bytes=1024,
    )

    assert digest is None
    assert status == "skipped_size"


def test_snapshot_respects_process_and_connection_limits(monkeypatch):
    fake_processes = [
        SimpleNamespace(info={
            "pid": 100,
            "name": "process-one",
            "ppid": 1,
            "exe": None,
        }),
        SimpleNamespace(info={
            "pid": 200,
            "name": "process-two",
            "ppid": 1,
            "exe": None,
        }),
    ]

    fake_connections = [
        SimpleNamespace(
            pid=100,
            type=1,
            laddr=("127.0.0.1", 5000),
            raddr=("127.0.0.1", 8000),
            status="ESTABLISHED",
        ),
        SimpleNamespace(
            pid=200,
            type=1,
            laddr=("127.0.0.1", 5001),
            raddr=("127.0.0.1", 8001),
            status="ESTABLISHED",
        ),
    ]

    monkeypatch.setattr(
        collector.psutil,
        "process_iter",
        lambda attrs: iter(fake_processes),
    )
    monkeypatch.setattr(
        collector.psutil,
        "net_connections",
        lambda kind: fake_connections,
    )
    monkeypatch.setattr(
        collector.psutil,
        "cpu_percent",
        lambda interval=None: 10.0,
    )
    monkeypatch.setattr(
        collector.psutil,
        "virtual_memory",
        lambda: SimpleNamespace(
            percent=40.0,
            total=1000,
            available=600,
        ),
    )
    monkeypatch.setattr(
        collector.psutil,
        "disk_usage",
        lambda path: SimpleNamespace(
            percent=50.0,
            total=2000,
            used=1000,
            free=1000,
        ),
    )

    snapshot = collector.collect_endpoint_snapshot(
        process_limit=1,
        connection_limit=1,
        hash_limit=0,
    )

    assert len(snapshot["processes"]) == 1
    assert len(snapshot["connections"]) == 1
    assert snapshot["collection_summary"]["processes_truncated"] is True
    assert snapshot["collection_summary"]["connections_truncated"] is True
    assert snapshot["resources"]["cpu_percent"] == 10.0
    assert snapshot["host"]["hostname"]
