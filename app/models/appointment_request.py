from app.extensions import db


class AppointmentRequest(db.Model):
    __tablename__ = 'appointmentRequests'
    __table_args__ = (
        db.CheckConstraint('"requestType" IN (\'CANCEL\',\'RESCHEDULE\',\'CHANGE_PROPOSAL\')', name='ckRequestsType'),
        db.CheckConstraint('("requestType" IN (\'CANCEL\',\'RESCHEDULE\') AND "requestedByRole" = \'PET_OWNER\') OR ("requestType" = \'CHANGE_PROPOSAL\' AND "requestedByRole" = \'RECEPTIONIST\')', name='ckRequestsRole'),
        db.CheckConstraint('"status" IN (\'PENDING\',\'ACCEPTED\',\'REJECTED\',\'WITHDRAWN\',\'EXPIRED\',\'SUPERSEDED\',\'INVALIDATED\')', name='ckRequestsStatus'),
        db.CheckConstraint('"originalStatus" IN (\'PENDING\',\'CONFIRMED\') AND ("requestType" = \'CHANGE_PROPOSAL\' OR "originalStatus" = \'CONFIRMED\')', name='ckRequestsOriginalStatus'),
        db.CheckConstraint('char_length("reason") <= 2000 AND "reason" ~ \'[^[:space:]]\' ', name='ckRequestsReason'),
        db.CheckConstraint('"originalEndTime" > "originalStartTime"', name='ckRequestsOriginalTime'),
        db.CheckConstraint('("requestType" = \'CANCEL\' AND "proposedVeterinarianID" IS NULL AND "proposedPreferredVeterinarianID" IS NULL AND "proposedDate" IS NULL AND "proposedStartTime" IS NULL AND "proposedEndTime" IS NULL AND "expiresAt" IS NULL AND "status" NOT IN (\'EXPIRED\',\'SUPERSEDED\')) OR ("requestType" <> \'CANCEL\' AND "proposedVeterinarianID" IS NOT NULL AND "proposedDate" IS NOT NULL AND "proposedStartTime" IS NOT NULL AND "proposedEndTime" IS NOT NULL AND "proposedEndTime" > "proposedStartTime" AND "expiresAt" IS NOT NULL AND "expiresAt" > "createdAt" AND ("proposedPreferredVeterinarianID" IS NULL OR "proposedPreferredVeterinarianID" = "proposedVeterinarianID"))', name='ckRequestsProposal'),
        db.CheckConstraint('("status" = \'PENDING\' AND "respondedAt" IS NULL AND "respondedByUserID" IS NULL AND "responseNote" IS NULL) OR ("status" <> \'PENDING\' AND "respondedAt" IS NOT NULL AND "respondedAt" >= "createdAt" AND ("status" IN (\'EXPIRED\',\'INVALIDATED\') OR "respondedByUserID" IS NOT NULL))', name='ckRequestsResponse'),
        db.CheckConstraint('("responseNote" IS NULL OR char_length("responseNote") <= 2000) AND ("status" NOT IN (\'REJECTED\',\'INVALIDATED\',\'SUPERSEDED\') OR ("responseNote" IS NOT NULL AND "responseNote" ~ \'[^[:space:]]\'))', name='ckRequestsResponseNote'),
        db.CheckConstraint('"parentRequestID" IS NULL OR ("parentRequestID" <> "requestID" AND "requestType" <> \'CANCEL\')', name='ckRequestsParent'),
        db.UniqueConstraint("appointmentID", "requestID", name="uqRequestsAppointmentRequest"),
        db.ForeignKeyConstraint(["appointmentID", "parentRequestID"], ["booking.appointmentRequests.appointmentID", "booking.appointmentRequests.requestID"], name="fkRequestsParent", ondelete="RESTRICT"),
        db.Index('uqRequestsOnePending', 'appointmentID', unique=True, postgresql_where=db.text('"status" = \'PENDING\'')),
        db.Index('idxRequestsHistory', 'appointmentID', 'createdAt'),
        db.Index('idxRequestsExpiry', 'status', 'expiresAt'),
        db.CheckConstraint(
            """
            "holdUntil" IS NULL OR (
                "requestType" IN ('RESCHEDULE', 'CHANGE_PROPOSAL')
                AND "expiresAt" IS NOT NULL
                AND "holdUntil" > "createdAt"
                AND "holdUntil" <= "expiresAt"
            )
            """,
            name="ckRequestsHoldUntil",
        ),

        db.Index(
            "idxRequestsActiveHold",
            "holdUntil",
            postgresql_where=db.text(
                '''"status" = 'PENDING' AND "holdUntil" IS NOT NULL'''
            ),
        ),
        db.Index('idxRequestsHoldVet', 'proposedDate', 'proposedVeterinarianID', 'proposedStartTime', postgresql_where=db.text('"status" = \'PENDING\'')),
        db.Index('idxRequestsHoldPet', 'proposedDate', 'originalPetID', 'originalServiceID', postgresql_where=db.text('"status" = \'PENDING\'')),
        {"schema": 'booking'},
    )

    requestID = db.Column(db.BigInteger, db.Identity(), primary_key=True)
    appointmentID = db.Column(db.BigInteger, db.ForeignKey('booking.appointments.appointmentID', ondelete="RESTRICT"), nullable=False)
    requestType = db.Column(db.String(30), nullable=False)
    requestedByUserID = db.Column(db.BigInteger, db.ForeignKey('auth.users.userID', ondelete="RESTRICT"), nullable=False)
    requestedByRole = db.Column(db.String(30), nullable=False)
    reason = db.Column(db.Text, nullable=False)
    status = db.Column(db.String(20), nullable=False, server_default='PENDING')
    originalStatus = db.Column(db.String(20), nullable=False)
    originalUpdatedAt = db.Column(db.DateTime(timezone=True), nullable=False)
    originalPetID = db.Column(db.BigInteger, db.ForeignKey('medical.pets.petID', ondelete="RESTRICT"), nullable=False)
    originalServiceID = db.Column(db.BigInteger, db.ForeignKey('clinic.services.serviceID', ondelete="RESTRICT"), nullable=False)
    originalVeterinarianID = db.Column(db.BigInteger, db.ForeignKey('clinic.veterinarians.veterinarianID', ondelete="RESTRICT"), nullable=True)
    originalPreferredVeterinarianID = db.Column(db.BigInteger, db.ForeignKey('clinic.veterinarians.veterinarianID', ondelete="RESTRICT"), nullable=True)
    originalDate = db.Column(db.Date, nullable=False)
    originalStartTime = db.Column(db.Time, nullable=False)
    originalEndTime = db.Column(db.Time, nullable=False)
    proposedVeterinarianID = db.Column(db.BigInteger, db.ForeignKey('clinic.veterinarians.veterinarianID', ondelete="RESTRICT"), nullable=True)
    proposedPreferredVeterinarianID = db.Column(db.BigInteger, db.ForeignKey('clinic.veterinarians.veterinarianID', ondelete="RESTRICT"), nullable=True)
    proposedDate = db.Column(db.Date, nullable=True)
    proposedStartTime = db.Column(db.Time, nullable=True)
    proposedEndTime = db.Column(db.Time, nullable=True)
    parentRequestID = db.Column(db.BigInteger, nullable=True)
    respondedByUserID = db.Column(db.BigInteger, db.ForeignKey('auth.users.userID', ondelete="RESTRICT"), nullable=True)
    responseNote = db.Column(db.Text, nullable=True)
    createdAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now())
    expiresAt = db.Column(db.DateTime(timezone=True), nullable=True)
    holdUntil = db.Column(
        db.DateTime(timezone=True),
        nullable=True
    )
    respondedAt = db.Column(db.DateTime(timezone=True), nullable=True)
    updatedAt = db.Column(db.DateTime(timezone=True), nullable=False, server_default=db.func.now(), server_onupdate=db.FetchedValue())
