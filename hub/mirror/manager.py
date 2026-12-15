import time
import uuid
from dataclasses import dataclass, field
from typing import Literal

MirrorStatus = Literal["pending_consent", "active", "declined", "stopped", "revoked"]


@dataclass
class ScreenMirrorSession:
    session_id: str
    user_id: str
    viewer_device_id: str
    source_device_id: str
    viewer_name: str = "Windows PC"
    source_name: str = "Phone"
    status: MirrorStatus = "pending_consent"
    view_only: bool = True
    created_at: float = field(default_factory=time.time)
    updated_at: float = field(default_factory=time.time)
    expires_at: float = 0.0

    def to_status_payload(self, extra: dict | None = None) -> dict:
        payload = {
            "type": "screen_mirror_status",
            "session_id": self.session_id,
            "viewer_device_id": self.viewer_device_id,
            "source_device_id": self.source_device_id,
            "viewer_name": self.viewer_name,
            "source_name": self.source_name,
            "status": self.status,
            "view_only": True,
        }
        if extra:
            payload.update(extra)
        return payload


class ScreenMirrorSessionManager:
    """
    Signaling-only coordinator for per-session, explicitly consented, view-only
    P2P LAN WebRTC screen mirroring. Never stores or relays media bytes.
    """

    def __init__(self, consent_timeout_seconds: float = 45.0):
        self._consent_timeout = consent_timeout_seconds
        self._sessions: dict[str, ScreenMirrorSession] = {}

    def get_session(self, session_id: str) -> ScreenMirrorSession | None:
        rec = self._sessions.get(session_id)
        if not rec:
            return None
        if rec.status == "pending_consent" and time.time() > rec.expires_at:
            rec.status = "stopped"
            rec.updated_at = time.time()
        return rec

    def list_active_for_user(self, user_id: str) -> list[ScreenMirrorSession]:
        return [
            s
            for s in self._sessions.values()
            if s.user_id == user_id and s.status in ("pending_consent", "active")
        ]

    def create_request(
        self,
        user_id: str,
        requester_device_id: str,
        viewer_device_id: str,
        source_device_id: str,
        viewer_name: str = "Windows PC",
        source_name: str = "Phone",
    ) -> tuple[ScreenMirrorSession, list[tuple[ScreenMirrorSession, str]]]:
        """
        Create a new view-only mirroring session. Any existing pending/active
        session on the source device is terminated first so silent stacking
        cannot occur.

        Consent rule: Only the source device itself (acting on an explicit phone
        UI consent tap) can create an immediately active session; viewer requests
        ALWAYS start in 'pending_consent'.
        """
        if not viewer_device_id or not source_device_id or viewer_device_id == source_device_id:
            raise ValueError("Mirror session requires distinct viewer and source devices")

        displaced: list[tuple[ScreenMirrorSession, str]] = []
        now = time.time()
        for existing in list(self._sessions.values()):
            if (
                existing.user_id == user_id
                and existing.status in ("pending_consent", "active")
                and (
                    existing.source_device_id == source_device_id
                    or existing.viewer_device_id == viewer_device_id
                )
            ):
                existing.status = "revoked"
                existing.updated_at = now
                peer = (
                    existing.viewer_device_id
                    if existing.source_device_id == requester_device_id
                    else existing.source_device_id
                )
                displaced.append((existing, peer))

        # Never allow a remote viewer to bypass phone consent
        phone_self_initiated = requester_device_id == source_device_id
        initial_status: MirrorStatus = "active" if phone_self_initiated else "pending_consent"

        session = ScreenMirrorSession(
            session_id=f"sm-{uuid.uuid4().hex[:10]}",
            user_id=user_id,
            viewer_device_id=viewer_device_id,
            source_device_id=source_device_id,
            viewer_name=viewer_name or "Windows PC",
            source_name=source_name or "Phone",
            status=initial_status,
            view_only=True,
            created_at=now,
            updated_at=now,
            expires_at=now + self._consent_timeout,
        )
        self._sessions[session.session_id] = session
        return session, displaced

    def respond_consent(
        self,
        session_id: str,
        user_id: str,
        responder_device_id: str,
        accepted: bool,
    ) -> tuple[bool, ScreenMirrorSession | None, str]:
        rec = self.get_session(session_id)
        if not rec or rec.user_id != user_id:
            return False, None, "Screen mirror session not found"
        if responder_device_id != rec.source_device_id:
            return False, rec, "Only the sharing phone can respond to mirror consent"
        if rec.status != "pending_consent":
            return False, rec, f"Mirror session is already {rec.status}"

        rec.status = "active" if accepted else "declined"
        rec.updated_at = time.time()
        return True, rec, "Accepted" if accepted else "Declined"

    def validate_signal(
        self,
        session_id: str,
        user_id: str,
        sender_device_id: str,
        signal_kind: Literal["offer", "answer", "ice"],
    ) -> tuple[bool, ScreenMirrorSession | None, str | None, str]:
        rec = self.get_session(session_id)
        if not rec or rec.user_id != user_id:
            return False, None, None, "Screen mirror session not found"
        if rec.status != "active":
            return False, rec, None, f"Mirror session is {rec.status}; consent required"

        if signal_kind == "offer":
            if sender_device_id != rec.source_device_id:
                return False, rec, None, "Only source device may send SDP offer"
            return True, rec, rec.viewer_device_id, "ok"

        if signal_kind == "answer":
            if sender_device_id != rec.viewer_device_id:
                return False, rec, None, "Only viewer device may send SDP answer"
            return True, rec, rec.source_device_id, "ok"

        if signal_kind == "ice":
            if sender_device_id == rec.source_device_id:
                return True, rec, rec.viewer_device_id, "ok"
            if sender_device_id == rec.viewer_device_id:
                return True, rec, rec.source_device_id, "ok"
            return False, rec, None, "Unauthorized participant for ICE candidate"

        return False, rec, None, "Unsupported signal kind"

    def stop_session(
        self,
        session_id: str,
        user_id: str,
        actor_device_id: str,
        reason: str = "stopped",
    ) -> tuple[ScreenMirrorSession | None, str | None]:
        rec = self.get_session(session_id)
        if not rec or rec.user_id != user_id:
            return None, None
        if actor_device_id not in (rec.source_device_id, rec.viewer_device_id):
            return None, None

        if rec.status in ("pending_consent", "active"):
            rec.status = "revoked" if reason in ("revoked", "disconnected") else "stopped"
            rec.updated_at = time.time()

        peer_id = (
            rec.viewer_device_id
            if actor_device_id == rec.source_device_id
            else rec.source_device_id
        )
        return rec, peer_id

    def revoke_device_sessions(
        self,
        user_id: str,
        device_id: str,
        reason: str = "disconnected",
    ) -> list[tuple[ScreenMirrorSession, str]]:
        now = time.time()
        revoked: list[tuple[ScreenMirrorSession, str]] = []
        for rec in list(self._sessions.values()):
            if rec.user_id != user_id:
                continue
            if rec.status not in ("pending_consent", "active"):
                continue
            if device_id not in (rec.source_device_id, rec.viewer_device_id):
                continue
            rec.status = "revoked"
            rec.updated_at = now
            peer_id = (
                rec.viewer_device_id
                if device_id == rec.source_device_id
                else rec.source_device_id
            )
            revoked.append((rec, peer_id))
        return revoked

    def clear(self) -> None:
        self._sessions.clear()


screen_mirror_manager = ScreenMirrorSessionManager()
