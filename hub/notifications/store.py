from collections import deque

from hub.config import settings
from hub.notifications.models import NotificationItem


class NotificationStore:
    """
    In-memory ring-buffered notification store (strictly zero disk persistence).
    """

    def __init__(self, maxlen: int = settings.NOTIFICATION_RING_BUFFER_SIZE):
        self._maxlen = maxlen
        self._buffers: dict[str, deque[NotificationItem]] = {}

    def add(self, user_id: str, item: NotificationItem) -> NotificationItem:
        buf = self._buffers.setdefault(user_id, deque(maxlen=self._maxlen))
        # Replace existing notification with same ID if updated
        for idx, existing in enumerate(buf):
            if existing.id == item.id:
                buf[idx] = item
                return item
        buf.append(item)
        return item

    def list_for_user(self, user_id: str, include_dismissed: bool = False, limit: int = 50) -> list[NotificationItem]:
        buf = self._buffers.get(user_id)
        if not buf:
            return []
        items = list(buf)
        if not include_dismissed:
            items = [n for n in items if not n.dismissed]
        items.reverse()  # Newest first
        return items[:limit]

    def get(self, user_id: str, notif_id: str) -> NotificationItem | None:
        buf = self._buffers.get(user_id)
        if not buf:
            return None
        for item in buf:
            if item.id == notif_id:
                return item
        return None

    def dismiss(self, user_id: str, notif_id: str) -> bool:
        item = self.get(user_id, notif_id)
        if not item:
            return False
        item.dismissed = True
        return True

    def clear_user(self, user_id: str) -> int:
        buf = self._buffers.get(user_id)
        if not buf:
            return 0
        count = sum(1 for n in buf if not n.dismissed)
        buf.clear()
        return count


notification_store = NotificationStore()
