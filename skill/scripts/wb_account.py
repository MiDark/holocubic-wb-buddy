#!/usr/bin/env python3
"""WorkBuddy 独立官方 OAuth 授权与计费数据拉取（零第三方工具依赖，跨平台可独立分发）。

工作原理（官方插件同源 OAuth 2.0 流程）：
1. 控制台点击「浏览器授权登录」→ 桥接向官方 /v2/plugin/auth/state 申请 state 与官方登录页 URL；
2. 用户在浏览器完成登录授权后，桥接通过 /v2/plugin/auth/token?state=... 轮询自动领回令牌（无需本地回调端口）；
3. 令牌保存在本项目的 apps/wb_buddy/runtime_oauth_auth.json（权限 0600，已加入 .gitignore）；
4. 后台线程定期用官方接口拉取三档积分与消耗明细；access 令牌临期或 401 时自动调用 refresh 接口续期并原子写回。

路径基准：Path(__file__).resolve() 自动定位项目根，不写死任何个人路径或局域网 IP。
"""
from __future__ import annotations

import base64
import json
import math
import os
import secrets
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_APP_DIR = SCRIPT_DIR.parent / "apps" / "wb_buddy" if SCRIPT_DIR.name == "tools" else None
if REPO_APP_DIR and (REPO_APP_DIR / "cat_catalog.json").is_file():
    OAUTH_FILE = REPO_APP_DIR / "runtime_oauth_auth.json"
else:
    RUN_DIR = SCRIPT_DIR / "runtime"
    RUN_DIR.mkdir(parents=True, exist_ok=True)
    OAUTH_FILE = RUN_DIR / "oauth_auth.json"

# 官方 API 端点与默认版本号（可用环境变量覆盖，不写死个人机器路径）
SITE_ENDPOINT = os.environ.get("WORKBUDDY_AUTH_ENDPOINT", "https://copilot.tencent.com")
BILL_BASES = [
    os.environ.get("WORKBUDDY_BILL_BASE", "https://copilot.tencent.com"),
    "https://www.codebuddy.cn",
]
APP_VERSION = os.environ.get("WORKBUDDY_APP_VERSION", "5.13.2")
UA = f"WorkBuddy/{APP_VERSION}"

# 订阅套餐编码（用于 CreditGroups 缺失时的兜底分组）
SUB_CODES = [
    "TCACA_code_001_PqouKr6QWV", "TCACA_code_002_AkiJS3ZHF5", "TCACA_code_003_FAnt7lcmRT",
    "TCACA_code_035_ArVxJcGDsm", "TCACA_code_039_KRcQj7wUat", "TCACA_code_040_mi9rCYg46x",
]

DIRECT_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))

_LOCK = threading.RLock()
OAUTH_STATE = {"status": "idle", "message": "", "url": "", "ts": 0.0}
_OAUTH_GEN = 0


class ApiError(RuntimeError):
    def __init__(self, message: str, code: int = 0, status: int = 0):
        super().__init__(message)
        self.code = code
        self.status = status


def _now_ms() -> int:
    return int(time.time() * 1000)


def _http_json(method: str, url: str, headers: dict, body: dict | None = None, timeout: float = 15.0):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        resp = DIRECT_OPENER.open(req, timeout=timeout)
        raw = resp.read().decode("utf-8", errors="ignore")
        status = resp.status
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", errors="ignore")
        status = e.code
    try:
        env = json.loads(raw)
    except Exception:
        raise ApiError(f"接口返回非 JSON（HTTP {status}）", status=status)
    code = int(env.get("code") or 0) if isinstance(env, dict) else 0
    if status >= 400 or code != 0:
        msg = (env.get("msg") or env.get("message") or "") if isinstance(env, dict) else ""
        raise ApiError(msg or f"HTTP {status} (code={code})", code=code, status=status)
    return env.get("data") if isinstance(env, dict) else {}


def _jwt_exp_ms(token: str) -> int:
    try:
        part = token.split(".")[1]
        part += "=" * (-len(part) % 4)
        payload = json.loads(base64.urlsafe_b64decode(part.encode("ascii")))
        exp = payload.get("exp")
        return int(exp * 1000) if exp else 0
    except Exception:
        return 0


def _fnum(v) -> float:
    try:
        n = float(v)
        return n if math.isfinite(n) else 0.0
    except Exception:
        return 0.0


def _parse_ms(v) -> int:
    if v is None or v == "":
        return 0
    if isinstance(v, (int, float)):
        return int(v if v > 1e11 else v * 1000)
    s = str(v).strip().replace("T", " ")
    try:
        t = time.strptime(s[:19], "%Y-%m-%d %H:%M:%S")
        return int(time.mktime(t) * 1000)
    except Exception:
        return 0


# ==================== 自有令牌存取与自动续期 ====================

def _load_own_oauth() -> dict:
    if OAUTH_FILE.is_file():
        try:
            d = json.loads(OAUTH_FILE.read_text(encoding="utf-8"))
            return d if isinstance(d, dict) else {}
        except Exception:
            return {}
    return {}


def _save_own_oauth(d: dict) -> None:
    OAUTH_FILE.parent.mkdir(parents=True, exist_ok=True)
    tmp = OAUTH_FILE.with_suffix(f".{os.getpid()}.{threading.get_ident()}.tmp")
    tmp.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")
    try:
        os.chmod(tmp, 0o600)
    except OSError:
        pass  # Windows 下 chmod 权限位语义不同，忽略即可
    os.replace(tmp, OAUTH_FILE)


def _normalize_token(data: dict, prev: dict | None = None) -> dict:
    prev = prev or {}
    access = data.get("accessToken") or data.get("access") or ""
    refresh = data.get("refreshToken") or data.get("refresh") or prev.get("refresh") or ""
    domain = data.get("domain") or prev.get("domain") or "www.workbuddy.cn"
    if domain.startswith("http"):
        domain = urllib.parse.urlparse(domain).hostname or "www.workbuddy.cn"
    exp = data.get("expires") or data.get("expiresAt")
    if exp and int(exp) < 1e11:
        exp = int(exp) * 1000
    if not exp and data.get("expiresIn"):
        exp = _now_ms() + int(data["expiresIn"]) * 1000
    if not exp and access:
        exp = _jwt_exp_ms(access)
    return {
        "access": access, "refresh": refresh, "expires": int(exp or 0),
        "domain": domain, "tokenType": data.get("tokenType") or "Bearer",
        "uid": prev.get("uid", ""), "account": prev.get("account", ""),
        "version": prev.get("version") or APP_VERSION, "updated_at": time.time(),
    }


def refresh_own_token() -> dict:
    a = _load_own_oauth()
    if not a.get("refresh"):
        raise ApiError("尚无刷新令牌，请点击「浏览器授权登录」")
    data = _http_json("POST", SITE_ENDPOINT + "/v2/plugin/auth/token/refresh", {
        "Content-Type": "application/json", "Accept": "application/json", "User-Agent": UA,
        "X-Refresh-Token": a["refresh"], "X-Auth-Refresh-Source": "plugin",
        "X-Domain": a.get("domain") or "www.workbuddy.cn",
    }, {}, timeout=15)
    if isinstance(data.get("data"), dict):
        data = data["data"]
    a2 = _normalize_token(data, a)
    if not a2["access"]:
        raise ApiError("刷新接口未返回新访问令牌")
    a2["account"] = a.get("account", "")
    a2["uid"] = a.get("uid", "")
    _save_own_oauth(a2)
    return a2


def resolve_auth(force_refresh: bool = False) -> dict | None:
    own = _load_own_oauth()
    if not own.get("access"):
        return None
    if force_refresh or not own.get("expires") or own["expires"] < _now_ms() + 120_000:
        try:
            own = refresh_own_token()
        except Exception:
            if not own.get("expires") or own["expires"] < _now_ms():
                raise
    return {
        "access": own["access"], "refresh": own.get("refresh", ""),
        "uid": own.get("uid") or "", "domain": own.get("domain") or "www.workbuddy.cn",
        "account_name": own.get("account") or "已授权账号", "mode": "oauth",
    }


# ==================== 官方授权登录（浏览器打开 + state 轮询自动回调） ====================

def start_oauth() -> dict:
    with _LOCK:
        if OAUTH_STATE["status"] == "pending" and time.time() - OAUTH_STATE["ts"] < 60:
            return dict(OAUTH_STATE)
        d = _http_json("POST", SITE_ENDPOINT + "/v2/plugin/auth/state?platform=workbuddy", {
            "Content-Type": "application/json", "Accept": "application/json", "User-Agent": UA,
            "X-No-Authorization": "true", "X-No-User-Id": "true",
            "X-No-Enterprise-Id": "true", "X-No-Department-Info": "true",
        }, {}, timeout=15)
        state = d.get("state")
        auth_url = d.get("authUrl")
        if not state or not auth_url:
            raise RuntimeError("官方未返回登录地址或 state")
        u = urllib.parse.urlparse(auth_url)
        if u.scheme != "https" or not u.hostname:
            raise RuntimeError("官方返回的登录地址不是有效的 HTTPS 链接")
        q = dict(urllib.parse.parse_qsl(u.query))
        q["version"] = APP_VERSION
        q["loginSessionId"] = secrets.token_hex(16)
        url = urllib.parse.urlunparse(u._replace(query=urllib.parse.urlencode(q)))
        global _OAUTH_GEN
        _OAUTH_GEN += 1
        gen = _OAUTH_GEN
        OAUTH_STATE.update({"status": "pending", "message": "请在打开的浏览器页面完成登录授权", "url": url, "ts": time.time()})
        threading.Thread(target=_oauth_poll, args=(state, gen), daemon=True).start()
        return dict(OAUTH_STATE)


def oauth_status() -> dict:
    with _LOCK:
        return dict(OAUTH_STATE)


def logout_oauth() -> None:
    global _OAUTH_GEN
    with _LOCK:
        _OAUTH_GEN += 1  # 作废仍在轮询的登录线程，防止退出后迟到回调重新写入令牌
        try:
            OAUTH_FILE.unlink(missing_ok=True)
        except Exception:
            pass
        OAUTH_STATE.update({"status": "idle", "message": "已退出授权", "url": "", "ts": time.time()})


def _poll_get(path: str, headers: dict, retry_codes: set, deadline: float, gen: int | None = None) -> dict:
    while time.time() < deadline:
        if gen is not None:
            with _LOCK:
                if gen != _OAUTH_GEN or OAUTH_STATE["status"] != "pending":
                    raise RuntimeError("__OAUTH_CANCELLED__")
        try:
            return _http_json("GET", SITE_ENDPOINT + path, {
                "Content-Type": "application/json", "Accept": "application/json", "User-Agent": UA, **headers,
            }, None, timeout=12) or {}
        except ApiError as e:
            if e.code not in retry_codes and e.status not in (408, 429):
                raise
        except Exception as e:
            if str(e) == "__OAUTH_CANCELLED__":
                raise
        time.sleep(1.5)
    raise RuntimeError("登录等待超时（5 分钟内未完成授权）")


def _oauth_poll(state: str, gen: int | None = None) -> None:
    if gen is None:
        with _LOCK:
            gen = _OAUTH_GEN
    deadline = time.time() + 300
    q = urllib.parse.quote(state, safe="")
    try:
        tok = _poll_get(f"/v2/plugin/auth/token?state={q}", {}, {11217}, deadline, gen)
        acc = _normalize_token(tok)
        if not acc["access"]:
            raise RuntimeError("授权返回中没有访问令牌")
        uid, name = "", ""
        try:
            who = _poll_get(f"/v2/plugin/login/account?state={q}", {
                "Authorization": "Bearer " + acc["access"], "X-Domain": acc["domain"],
                "X-No-User-Id": "true", "X-No-Enterprise-Id": "true",
            }, {12151}, min(deadline, time.time() + 45), gen)
            uid = str(who.get("uid") or "")
            name = str(who.get("nickname") or who.get("name") or who.get("accountName") or who.get("username") or "")
        except Exception as e:
            if str(e) == "__OAUTH_CANCELLED__":
                raise
        acc["uid"] = uid
        acc["account"] = name or "授权账号"
        acc["saved_at"] = time.time()
        with _LOCK:
            if gen != _OAUTH_GEN or OAUTH_STATE["status"] != "pending":
                return
            _save_own_oauth(acc)
            OAUTH_STATE.update({"status": "done", "message": f"授权成功，已连接 {acc['account']}", "ts": time.time()})
    except Exception as e:
        if str(e) == "__OAUTH_CANCELLED__":
            return
        with _LOCK:
            if gen == _OAUTH_GEN and OAUTH_STATE["status"] == "pending":
                OAUTH_STATE.update({"status": "error", "message": f"登录未完成：{e}", "ts": time.time()})


# ==================== 计费数据拉取（支持 401 自动刷新重试一次） ====================

def _meter_raw(access: str, uid: str, domain: str, path: str, body: dict | None = None) -> dict:
    hdrs = {
        "Content-Type": "application/json", "Accept": "application/json", "User-Agent": UA,
        "Authorization": "Bearer " + access, "X-User-Id": uid or "", "X-Domain": domain or "www.workbuddy.cn",
        "X-Product": "SaaS", "X-IDE-Type": "WorkBuddy", "X-Client-Platform": "web", "Language": "zh-CN",
    }
    last_err = None
    for base in BILL_BASES:
        try:
            return _http_json("POST", base + path, hdrs, body or {}, timeout=15) or {}
        except ApiError as e:
            last_err = e
            if e.status in (401, 403):
                raise
    raise last_err or ApiError("计费接口请求失败")


def _meter(access: str, uid: str, domain: str, path: str, body: dict | None = None) -> dict:
    try:
        return _meter_raw(access, uid, domain, path, body)
    except ApiError as e:
        if e.status == 401 or e.code == 401:
            fresh = resolve_auth(force_refresh=True)
            if fresh:
                return _meter_raw(fresh["access"], fresh["uid"], fresh["domain"], path, body)
        raise


def fetch_billing_snapshot() -> dict:
    try:
        auth = resolve_auth()
    except Exception as e:
        return {"ok": False, "error": f"登录凭证续期失败，请重新授权登录（{e}）"}
    if not auth:
        return {"ok": False, "auth": False, "error": "尚未连接 WorkBuddy 账号，请点击下方「浏览器授权登录」完成一次官方授权"}

    try:
        access, uid, domain = auth["access"], auth["uid"], auth["domain"]
        summary = _meter(access, uid, domain, "/billing/meter/get-user-resource-summary", {})
    except Exception as e:
        return {"ok": False, "error": f"拉取积分失败：{e}（如凭证已过期请点击重新授权登录）"}

    groups = summary.get("CreditGroups") or []
    sub_code = summary.get("SubscriptionPackageCode") or ""
    b_used = b_tot = e_used = e_tot = 0.0
    if groups:
        base_g = next((g for g in groups if g.get("Kind") == "plan_base"), None)
        tot_all = sum(_fnum(g.get("CycleTotalCapacity")) for g in groups)
        rem_all = sum(_fnum(g.get("CycleRemainCapacity")) for g in groups)
        tot_used = max(0.0, tot_all - rem_all)
        if base_g is not None:
            b_tot = _fnum(base_g.get("CycleTotalCapacity"))
            b_used = b_tot - _fnum(base_g.get("CycleRemainCapacity"))
        e_tot = max(0.0, tot_all - b_tot)
        e_used = max(0.0, tot_used - max(0.0, b_used))
    else:
        pk = summary.get("Packages") or []
        codes = set(SUB_CODES) | ({sub_code} if sub_code else set())
        for p in pk:
            t, r = _fnum(p.get("CycleTotalCapacity")), _fnum(p.get("CycleRemainCapacity"))
            if (p.get("PackageCode") or "") in codes:
                b_tot += t; b_used += max(0.0, t - r)
            else:
                e_tot += t; e_used += max(0.0, t - r)

    reset_days = None
    try:
        pp = _meter(access, uid, domain, "/billing/meter/get-user-resource-paid-packages", {
            "PageNumber": 1, "PageSize": 20, "Status": [0, 3], "PackageCodes": ([sub_code] if sub_code else SUB_CODES),
            "NeedRenewInfo": True,
        })
        ends = []
        for a in (pp.get("Accounts") or []):
            ms = _parse_ms(a.get("CycleEndTime")) or _parse_ms(a.get("DeductionEndTime"))
            if ms > _now_ms():
                ends.append(ms)
        if ends:
            reset_days = max(0, int(math.ceil((min(ends) - _now_ms()) / 86400000.0)))
    except Exception:
        pass

    tiers = {
        "base": {"used": round(b_used, 2), "total": round(b_tot, 2), "reset_days": reset_days},
        "extra": {"used": round(e_used, 2), "total": round(e_tot, 2), "reset_days": None},
        "total": {"used": round(b_used + e_used, 2), "total": round(b_tot + e_tot, 2), "reset_days": reset_days},
    }

    end_d = time.strftime("%Y-%m-%d", time.localtime())
    start_d = time.strftime("%Y-%m-%d", time.localtime(time.time() - 4 * 86400))
    events = []
    for pg in range(1, 11):
        d = _meter(access, uid, domain, "/billing/meter/get-user-request-usage", {
            "startTime": start_d + " 00:00:00", "endTime": end_d + " 23:59:59", "pageNum": pg, "pageSize": 100,
        })
        rows = d.get("data") or []
        total = int(d.get("total") or 0)
        for idx, r in enumerate(rows):
            cv = _fnum(r.get("credit"))
            ts = _parse_ms(r.get("requestTime"))
            if ts > 0 and cv > 0:
                events.append({"id": str(r.get("requestId") or f"{ts}_{pg}_{idx}"), "ts": ts, "tokens": round(cv, 4), "kind": "credit"})
        if not rows or len(rows) < 100 or (total and pg * 100 >= total):
            break

    return {
        "ok": True, "tiers": tiers, "events": events,
        "account_name": auth["account_name"], "mode": "oauth",
        "synced_at": time.time(),
    }


if __name__ == "__main__":
    snap = fetch_billing_snapshot()
    print(json.dumps({k: v for k, v in snap.items() if k != "events"}, ensure_ascii=False, indent=2))
    print("credit events:", len(snap.get("events", [])))
