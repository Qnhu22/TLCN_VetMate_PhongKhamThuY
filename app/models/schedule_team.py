"""Rotation templates only; actual availability remains WorkingSchedule."""
from app.extensions import db


class ScheduleTeam(db.Model):
    __tablename__ = "scheduleTeams"
    __table_args__ = (
        db.CheckConstraint('length(trim("name")) > 0'),
        db.CheckConstraint('"morningStartTime" < "morningEndTime" AND "morningEndTime" <= "afternoonStartTime" AND "afternoonStartTime" < "afternoonEndTime"'),
        {"schema": "clinic"},
    )
    teamID = db.Column(db.BigInteger, primary_key=True)
    name = db.Column(db.String(150), nullable=False, unique=True)
    anchorMonday = db.Column(db.Date, nullable=False)
    morningStartTime = db.Column(db.Time, nullable=False)
    morningEndTime = db.Column(db.Time, nullable=False)
    afternoonStartTime = db.Column(db.Time, nullable=False)
    afternoonEndTime = db.Column(db.Time, nullable=False)
    isActive = db.Column(db.Boolean, nullable=False, server_default=db.true())
    note = db.Column(db.String(2000))


class ScheduleTeamRule(db.Model):
    __tablename__ = "scheduleTeamRules"
    __table_args__ = (
        db.UniqueConstraint("teamID", "veterinarianID", "weekParity", "weekday", name="uqScheduleTeamRule"),
        db.CheckConstraint('"weekParity" IN (0,1) AND "weekday" BETWEEN 0 AND 6'),
        db.Index("uqTeamEmergencyRule", "teamID", "weekParity", "weekday", unique=True,
                 postgresql_where=db.text('"isEmergencyLead"'), sqlite_where=db.text('"isEmergencyLead"')),
        {"schema": "clinic"},
    )
    ruleID = db.Column(db.BigInteger, primary_key=True)
    teamID = db.Column(db.BigInteger, db.ForeignKey("clinic.scheduleTeams.teamID", ondelete="RESTRICT"), nullable=False)
    veterinarianID = db.Column(db.BigInteger, db.ForeignKey("clinic.veterinarians.veterinarianID", ondelete="RESTRICT"), nullable=False)
    weekParity = db.Column(db.Integer, nullable=False)
    weekday = db.Column(db.Integer, nullable=False)
    isEmergencyLead = db.Column(db.Boolean, nullable=False, server_default=db.false())
