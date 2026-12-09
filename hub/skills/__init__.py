from hub.skills.base import Skill, SkillRegistry, skill_registry
from hub.skills.calls import register_call_skills
from hub.skills.clipboard import register_clipboard_skills
from hub.skills.device_control import register_device_control_skills
from hub.skills.files import register_file_skills
from hub.skills.handover import register_handover_skills
from hub.skills.messaging import register_messaging_skills
from hub.skills.notifications import register_notification_skills
from hub.skills.personal import register_personal_skills
from hub.skills.productivity import register_productivity_skills
from hub.skills.reminders import register_reminder_skills
from hub.skills.sms import register_sms_skills
from hub.skills.system import register_system_skills


def init_skills():
    register_system_skills()
    register_reminder_skills()
    register_messaging_skills()
    register_file_skills()
    register_clipboard_skills()
    register_handover_skills()
    register_personal_skills()
    register_notification_skills()
    register_call_skills()
    register_sms_skills()
    register_productivity_skills()
    register_device_control_skills()

# Initialize on import
init_skills()

__all__ = ["Skill", "SkillRegistry", "init_skills", "skill_registry"]
