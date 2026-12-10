import logging
import time

from fastapi import APIRouter, Response, status
from sqlalchemy import text

from hub.db import SessionLocal
from hub.registry import registry
from hub.reliability.breaker import circuit_registry

logger = logging.getLogger(__name__)

router = APIRouter(tags=["reliability"])

class MetricsCollector:
    """
    Collects runtime counters and latencies for Prometheus-style metric export.
    """
    def __init__(self):
        # (skill, outcome) -> count
        self._command_counts: dict[tuple[str, str], int] = {}
        # provider -> count
        self._provider_failures: dict[str, int] = {}
        # outcome -> count
        self._arbitration_counts: dict[str, int] = {}
        # Latency samples (capped to last 100)
        self._stt_latencies: list[float] = []
        self._llm_latencies: list[float] = []
        # Phase 7: Notifications, Calls & SMS fixed-enum counters
        self._notifications_relayed: int = 0
        self._notifications_filtered: dict[str, int] = {}
        self._notification_actions: dict[str, int] = {}
        self._call_actions: dict[str, int] = {}
        self._sms_sent: dict[str, int] = {}
        self._sms_blocked: dict[str, int] = {}
        self.start_time = time.time()

    def record_notification_relayed(self):
        self._notifications_relayed += 1

    def record_notification_filtered(self, reason: str):
        safe_reason = reason if reason in ("not_allowlisted", "blocked_app", "otp", "invalid") else "invalid"
        self._notifications_filtered[safe_reason] = self._notifications_filtered.get(safe_reason, 0) + 1

    def record_notification_action(self, outcome: str):
        safe_status = outcome if outcome in ("ok", "expired", "unsupported", "error") else "error"
        self._notification_actions[safe_status] = self._notification_actions.get(safe_status, 0) + 1

    def record_call_action(self, outcome: str):
        safe_status = outcome if outcome in ("ok", "ended", "error") else "error"
        self._call_actions[safe_status] = self._call_actions.get(safe_status, 0) + 1

    def record_sms_sent(self, outcome: str):
        safe_status = outcome if outcome in ("ok", "error", "cancelled") else "error"
        self._sms_sent[safe_status] = self._sms_sent.get(safe_status, 0) + 1

    def record_sms_blocked(self, reason: str):
        safe_reason = (
            reason
            if reason in ("rate_limit_hour", "rate_limit_day", "blocked_prefix", "invalid_number")
            else "invalid_number"
        )
        self._sms_blocked[safe_reason] = self._sms_blocked.get(safe_reason, 0) + 1

    def record_command(self, skill: str, outcome: str):
        key = (skill or "unknown", outcome or "unknown")
        self._command_counts[key] = self._command_counts.get(key, 0) + 1

    def record_provider_failure(self, provider: str):
        self._provider_failures[provider] = self._provider_failures.get(provider, 0) + 1

    def record_arbitration(self, outcome: str):
        self._arbitration_counts[outcome] = self._arbitration_counts.get(outcome, 0) + 1

    def record_stt_latency(self, seconds: float):
        self._stt_latencies.append(seconds)
        if len(self._stt_latencies) > 200:
            self._stt_latencies.pop(0)

    def record_llm_latency(self, seconds: float):
        self._llm_latencies.append(seconds)
        if len(self._llm_latencies) > 200:
            self._llm_latencies.pop(0)

    def generate_prometheus(self, connected_devices_count: int) -> str:
        lines = []

        # Connected devices gauge
        lines.append("# HELP onebridge_connected_devices Number of currently online devices.")
        lines.append("# TYPE onebridge_connected_devices gauge")
        lines.append(f"onebridge_connected_devices {connected_devices_count}")

        # Commands counter
        lines.append("# HELP onebridge_commands_total Total commands executed by skill and outcome.")
        lines.append("# TYPE onebridge_commands_total counter")
        for (skill, outcome), count in self._command_counts.items():
            lines.append(f'onebridge_commands_total{{skill="{skill}",outcome="{outcome}"}} {count}')
        if not self._command_counts:
            lines.append('onebridge_commands_total{skill="none",outcome="none"} 0')

        # Provider failures counter
        lines.append("# HELP onebridge_provider_failures_total Total failure count by provider.")
        lines.append("# TYPE onebridge_provider_failures_total counter")
        for prov, count in self._provider_failures.items():
            lines.append(f'onebridge_provider_failures_total{{provider="{prov}"}} {count}')
        if not self._provider_failures:
            lines.append('onebridge_provider_failures_total{provider="none"} 0')

        # Wake arbitration counter
        lines.append("# HELP onebridge_arbitration_total Total wake arbitration decisions by outcome.")
        lines.append("# TYPE onebridge_arbitration_total counter")
        for outc, count in self._arbitration_counts.items():
            lines.append(f'onebridge_arbitration_total{{outcome="{outc}"}} {count}')
        if not self._arbitration_counts:
            lines.append('onebridge_arbitration_total{outcome="none"} 0')

        # Latency summaries
        avg_stt = sum(self._stt_latencies) / len(self._stt_latencies) if self._stt_latencies else 0.0
        lines.append("# HELP onebridge_stt_latency_seconds Average STT latency in seconds.")
        lines.append("# TYPE onebridge_stt_latency_seconds gauge")
        lines.append(f"onebridge_stt_latency_seconds {avg_stt:.4f}")

        avg_llm = sum(self._llm_latencies) / len(self._llm_latencies) if self._llm_latencies else 0.0
        lines.append("# HELP onebridge_llm_latency_seconds Average LLM latency in seconds.")
        lines.append("# TYPE onebridge_llm_latency_seconds gauge")
        lines.append(f"onebridge_llm_latency_seconds {avg_llm:.4f}")

        # Hub uptime
        uptime = time.time() - self.start_time
        lines.append("# HELP onebridge_hub_uptime_seconds Hub uptime in seconds.")
        lines.append("# TYPE onebridge_hub_uptime_seconds gauge")
        lines.append(f"onebridge_hub_uptime_seconds {uptime:.1f}")

        # Phase 7: Notifications, Calls & SMS metrics
        lines.append("# HELP notifications_relayed_total Total phone notifications mirrored to paired devices.")
        lines.append("# TYPE notifications_relayed_total counter")
        lines.append(f"notifications_relayed_total {self._notifications_relayed}")

        lines.append("# HELP notifications_filtered_total Total notifications filtered before mirroring.")
        lines.append("# TYPE notifications_filtered_total counter")
        for reason, count in self._notifications_filtered.items():
            lines.append(f'notifications_filtered_total{{reason="{reason}"}} {count}')
        if not self._notifications_filtered:
            lines.append('notifications_filtered_total{reason="none"} 0')

        lines.append("# HELP notification_actions_total Total notification actions dispatched.")
        lines.append("# TYPE notification_actions_total counter")
        for st, count in self._notification_actions.items():
            lines.append(f'notification_actions_total{{status="{st}"}} {count}')
        if not self._notification_actions:
            lines.append('notification_actions_total{status="none"} 0')

        lines.append("# HELP call_actions_total Total remote call actions processed.")
        lines.append("# TYPE call_actions_total counter")
        for st, count in self._call_actions.items():
            lines.append(f'call_actions_total{{status="{st}"}} {count}')
        if not self._call_actions:
            lines.append('call_actions_total{status="none"} 0')

        lines.append("# HELP sms_sent_total Total outbound SMS dispatches by status.")
        lines.append("# TYPE sms_sent_total counter")
        for st, count in self._sms_sent.items():
            lines.append(f'sms_sent_total{{status="{st}"}} {count}')
        if not self._sms_sent:
            lines.append('sms_sent_total{status="none"} 0')

        lines.append("# HELP sms_blocked_total Total outbound SMS requests blocked by safety gates.")
        lines.append("# TYPE sms_blocked_total counter")
        for reason, count in self._sms_blocked.items():
            lines.append(f'sms_blocked_total{{reason="{reason}"}} {count}')
        if not self._sms_blocked:
            lines.append('sms_blocked_total{reason="none"} 0')

        return "\n".join(lines) + "\n"

metrics_collector = MetricsCollector()

@router.get("/health")
def health_check():
    """
    Liveness and readiness check: verifies database connection,
    circuit breaker status, and uptime.
    """
    db_ok = False
    try:
        with SessionLocal() as db:
            db.execute(text("SELECT 1"))
            db_ok = True
    except Exception as e:
        logger.error(f"Health check DB ping failed: {e}")

    connected_count = len(registry._devices)
    breakers = circuit_registry.all_states()

    overall_status = "healthy" if db_ok else "unhealthy"
    status_code = status.HTTP_200_OK if db_ok else status.HTTP_503_SERVICE_UNAVAILABLE

    import json
    data = {
        "status": overall_status,
        "database": db_ok,
        "connected_devices": connected_count,
        "circuit_breakers": breakers,
        "uptime_seconds": round(time.time() - metrics_collector.start_time, 1)
    }

    return Response(
        content=json.dumps(data),
        media_type="application/json",
        status_code=status_code
    )

@router.get("/metrics")
def metrics_endpoint():
    """
    Prometheus-compatible metrics endpoint.
    """
    connected_count = len(registry._devices)
    metrics_text = metrics_collector.generate_prometheus(connected_count)
    return Response(content=metrics_text, media_type="text/plain; version=0.0.4; charset=utf-8")
