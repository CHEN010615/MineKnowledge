"""Assertions shared by the local simulator run and GitHub Actions."""

APP = "4cecd1423e8bb536526a85fe08281a4c8eae58ec"
CORE = "390c3ffff72134cc184973d0b137b8a6145c0dfa"
VERSION = "0.3.0"


def check_requests(stats, protocol):
    a, b = "/v1/chat/completions", "/v1/messages"
    if protocol == "anthropic":
        a, b = b, a
    expected = {
        "probe": ["/probe" + a],
        "a": ["/a" + a] * 3,
        "b": ["/b" + b],
        "slow": ["/slow" + b],
        "limit": [],
    }
    for target in set(expected) | set(stats):
        paths = expected.get(target, [])
        if stats[target] != {"count": len(paths), "paths": paths}:
            raise ValueError(f"Unexpected request count or route for {target}")
    print(protocol, "probe=1 A=3 B=1 moved=0 slow=1, routes verified")


def verified_versions(stages, app_version):
    if stages != ["ui", "openai", "anthropic", "offline", "upgrade"]:
        raise ValueError("Incomplete end-to-end run")
    return f"""# 由整合流水线在模拟器端到端验收通过后生成。
[mk-core]
version = "{VERSION}"
revision = "{CORE}"

[mk-app-ios]
version = "{app_version}"
revision = "{APP}"
core = "{VERSION}"
"""
