"""Read localparam values from the SystemVerilog packages, so the Python models
always use exactly the numbers the RTL uses."""

import re
from pathlib import Path

RTL = Path(__file__).resolve().parent.parent / "src"


def _number(text, known):
    text = text.strip()
    m = re.fullmatch(r"(\d+)?'([hdb])([0-9a-fA-F_]+)", text)
    if m:
        return int(m.group(3).replace("_", ""), {"h": 16, "d": 10, "b": 2}[m.group(2)])
    text = re.sub(r"(?<=\d)_(?=\d)", "", text)  # 400_000 -> 400000
    for name, value in known.items():  # Expressions such as 1 << GRID_BITS
        text = re.sub(rf"\b{name}\b", str(value), text)
    return int(eval(text, {"__builtins__": {}}))


def read(package):
    """Return {name: int or list of ints} for every localparam in lidar/src/<package>.sv."""
    src = re.sub(r"//[^\n]*", "", (RTL / f"{package}.sv").read_text())
    params = {}
    for m in re.finditer(r"localparam\s+(?:int|logic\s*\[[^\]]*\])\s+(\w+)\s*(\[[^\]]*\])?\s*=\s*([^;]+);", src):
        name, is_array, value = m.group(1), m.group(2), m.group(3)
        if is_array:
            items = re.findall(r"[\w']+", value.replace("'{", " "))
            params[name] = [_number(i, params) for i in items]
        else:
            params[name] = _number(value, params)
    return params
