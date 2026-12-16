from flask_login import UserMixin

from app.extensions import db


class User(UserMixin, db.Model):
    __tablename__ = "users"
    __table_args__ = {"schema": "auth"}

    userID = db.Column(
        "userID",
        db.BigInteger,
        primary_key=True,
    )

    email = db.Column(
        "email",
        db.String(255),
        nullable=False,
        unique=True,
    )

    passwordHash = db.Column(
        "passwordHash",
        db.String(255),
        nullable=False,
    )

    fullName = db.Column(
        "fullName",
        db.String(150),
        nullable=False,
    )

    phone = db.Column(
        "phone",
        db.String(20),
        nullable=True,
    )

    avatarUrl = db.Column(
        "avatarUrl",
        db.Text,
        nullable=True,
    )

    status = db.Column(
        "status",
        db.String(30),
        nullable=False,
    )

    lastLoginAt = db.Column(
        "lastLoginAt",
        db.DateTime(timezone=True),
        nullable=True,
    )

    createdAt = db.Column(
    "createdAt",
    db.DateTime(timezone=True),
    nullable=False,
    server_default=db.func.now(),
)

    updatedAt = db.Column(
    "updatedAt",
    db.DateTime(timezone=True),
    nullable=False,
    server_default=db.func.now(),
    onupdate=db.func.now(),
)
    
    roles = db.relationship(
    "Role",
    secondary="auth.userRoles",
    lazy="selectin",
)

    @property
    def is_active(self):
        return self.status == "ACTIVE"

    def get_id(self):
        return str(self.userID)
    
    def assigned_role_codes(self):
        return [r.roleCode for r in self.roles if r.isActive]

    def working_role(self):
        from flask import has_request_context, session
        from flask_login import current_user
        if not has_request_context() or not current_user.is_authenticated or current_user.userID != self.userID:
            return None
        codes = self.assigned_role_codes()
        if len(codes) == 1:
            return codes[0]
        return session.get("working_role") if session.get("working_role") in codes else None

    def _effective_roles(self):
        from flask import has_request_context
        from flask_login import current_user
        if has_request_context() and current_user.is_authenticated and current_user.userID == self.userID:
            return [r for r in self.roles if r.roleCode == self.working_role() and self.status == "ACTIVE"]
        return self.roles

    def has_role(self, role_code):
        return any(
            role.roleCode == role_code
            and role.isActive
            for role in self._effective_roles()
        )
        
    def has_permission(self, permission_code):
        return any(
            permission.permissionCode == permission_code
            and permission.isActive
            for role in self._effective_roles()
            if role.isActive
            for permission in role.permissions
        )