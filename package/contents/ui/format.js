// Number and date helpers shared by the widget's QML files.

// 1,284 stays exact; 12.9K and 4.2M are compacted.
function compact(n) {
    if (n === null || n === undefined || isNaN(n)) {
        return "–";
    }
    const a = Math.abs(n);
    if (a < 10000) {
        return Number(n).toLocaleString(Qt.locale(), "f", 0);
    }
    if (a < 1e6) {
        return trim(n / 1000) + "K";
    }
    return trim(n / 1e6) + "M";
}

// Like compact(), but never rounds down: for upper bounds (10,049 -> 10.1K).
function compactUp(n) {
    if (n === null || n === undefined || isNaN(n) || Math.abs(n) < 10000) {
        return compact(n);
    }
    const step = Math.abs(n) < 1e5 ? 100 : Math.abs(n) < 1e6 ? 1000 : Math.abs(n) < 1e8 ? 1e5 : 1e6;
    return compact(Math.ceil(n / step) * step);
}

function trim(x) {
    return (Math.abs(x) < 100 ? x.toFixed(1) : Math.round(x).toString()).replace(/\.0$/, "");
}

// "2026-12-02" -> local Date (no UTC shift)
function parseDay(s) {
    const p = s.split("-");
    return new Date(+p[0], +p[1] - 1, +p[2]);
}

function formatDay(s, format) {
    return parseDay(s).toLocaleDateString(Qt.locale(), format);
}

// Signed percentage change, or null when there is nothing to compare with.
function percentChange(current, previous) {
    if (previous === null || previous === undefined) {
        return null;
    }
    if (previous === 0) {
        return current === 0 ? 0 : Infinity;
    }
    return (current - previous) / previous * 100;
}

function arrow(change) {
    return change > 0 ? "▲" : change < 0 ? "▼" : "–";
}
