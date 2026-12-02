"""Choose an installed, available iPhone on iOS 17+, never guess a device name."""
import json
import re
import sys


def model_rank(name):
    """Prefer a recent numbered iPhone, then Pro, over SE or an unnamed device."""
    if "SE" in name:
        generation = 0
    else:
        match = re.search(r"iPhone\s+(\d+)", name)
        generation = int(match.group(1)) if match else 1
    if "Pro Max" in name:
        variant = 2
    elif "Pro" in name:
        variant = 1
    else:
        variant = 0
    return (generation, variant)


def select_device(payload):
    candidates = []
    for runtime, devices in payload.get("devices", {}).items():
        version = re.search(r"\.iOS-(\d+)-(\d+)(?:-(\d+))?$", runtime)
        if not version or int(version.group(1)) < 17:
            continue
        rank = tuple(int(part or 0) for part in version.groups())
        for device in devices:
            name = device.get("name", "")
            if device.get("isAvailable") is True and name.startswith("iPhone"):
                identifier = device.get("udid", "")
                if re.fullmatch(r"[0-9a-fA-F-]{36}", identifier):
                    candidates.append((rank, model_rank(name), name, identifier))
    if not candidates:
        raise ValueError("No available iPhone simulator with iOS 17 or newer was found.")
    return sorted(candidates, reverse=True)[0][3]


def select_iphone12(payload):
    """Prefer an iPhone 12, then the same 390-point body (13, 14), then any later standard iPhone."""
    blocked = ("mini", "Plus", "Pro", "Max", "SE", "Air")
    candidates = []
    for runtime, devices in payload.get("devices", {}).items():
        version = re.search(r"\.iOS-(\d+)-(\d+)(?:-(\d+))?$", runtime)
        if not version or int(version.group(1)) < 17:
            continue
        ios = tuple(int(part or 0) for part in version.groups())
        for device in devices:
            name = device.get("name", "")
            if device.get("isAvailable") is not True or not name.startswith("iPhone"):
                continue
            if any(word in name for word in blocked):
                continue
            match = re.search(r"iPhone\s+(\d+)$", name)
            if not match:
                continue
            generation = int(match.group(1))
            if generation == 12:
                distance = 0
            elif generation in (13, 14):
                distance = generation - 12
            elif generation > 14:
                distance = 10 + (generation - 14)
            else:
                distance = 40 + (12 - generation)
            identifier = device.get("udid", "")
            if re.fullmatch(r"[0-9a-fA-F-]{36}", identifier):
                candidates.append((distance, -ios[0], -ios[1], name, identifier))
    if not candidates:
        return select_device(payload)
    return sorted(candidates)[0][4]


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as stream:
        payload = json.load(stream)
    mode = sys.argv[2] if len(sys.argv) > 2 else ""
    print(select_iphone12(payload) if mode == "iphone12" else select_device(payload))
