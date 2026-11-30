import hashlib
import secrets

from fastapi import Depends, HTTPException, Security, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from hub.config import settings
from hub.db import Device, get_db, utcnow

security = HTTPBearer(auto_error=False)

def generate_device_token() -> str:
    return secrets.token_urlsafe(32)

def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()

def get_device_by_token(db: Session, token: str) -> Device | None:
    if not token:
        return None
    token_h = hash_token(token)
    device = db.query(Device).filter(Device.token_hash == token_h).first()
    if not device:
        return None
    if getattr(device, "is_revoked", False):
        return None
    if device.last_seen:
        last = device.last_seen.replace(tzinfo=None)
        if (utcnow() - last).days > settings.DEVICE_TOKEN_INACTIVITY_DAYS:
            return None
    return device

def get_current_device(
    auth: HTTPAuthorizationCredentials | None = Security(security),
    db: Session = Depends(get_db)
) -> Device:
    token: str | None = None
    if auth:
        token = auth.credentials
    
    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing device token"
        )
    
    device = get_device_by_token(db, token)
    if not device:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid device token"
        )
    return device
