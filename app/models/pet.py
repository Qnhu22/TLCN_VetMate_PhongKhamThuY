
import secrets
from uuid import uuid4

from app.extensions import db


class Pet(db.Model):
    __tablename__ = "pets"

    __table_args__ = (
        db.CheckConstraint('"isTemporary" OR ("ownerID" IS NOT NULL AND "speciesID" IS NOT NULL)', name="ckPetsCompleteIdentity"),
        db.CheckConstraint('"breedID" IS NULL OR "speciesID" IS NOT NULL', name="ckPetsBreedNeedsSpecies"),
        db.ForeignKeyConstraint(
            ["breedID", "speciesID"],
            [
                "medical.breeds.breedID",
                "medical.breeds.speciesID",
            ],
            name="fkPetsBreedSpecies",
            ondelete="RESTRICT",
        ),
        {"schema": "medical"},
    )

    petID = db.Column(
        "petID",
        db.BigInteger,
        primary_key=True,
    )

    ownerID = db.Column(
        "ownerID",
        db.BigInteger,
        db.ForeignKey(
            "medical.ownerProfiles.ownerID",
            ondelete="RESTRICT",
        ),
        nullable=True,
    )

    speciesID = db.Column(
        "speciesID",
        db.BigInteger,
        db.ForeignKey(
            "medical.species.speciesID",
            ondelete="RESTRICT",
        ),
        nullable=True,
    )

    breedID = db.Column(
        "breedID",
        db.BigInteger,
        nullable=True,
    )

    isTemporary = db.Column(db.Boolean, nullable=False, server_default=db.false())
    temporaryContactName = db.Column(db.String(150))
    temporaryContactPhone = db.Column(db.String(30))

    name = db.Column(
        "name",
        db.String(150),
        nullable=False,
    )

    petCode = db.Column(
        "petCode",
        db.String(30),
        nullable=False,
        unique=True,
        default=lambda: "PET" + uuid4().hex[:16].upper(),
    )

    sex = db.Column(
        "sex",
        db.String(10),
        nullable=False,
        server_default="UNKNOWN",
    )

    dateOfBirth = db.Column(
        "dateOfBirth",
        db.Date,
        nullable=True,
    )

    color = db.Column(
        "color",
        db.String(100),
        nullable=True,
    )

    sterilized = db.Column(
        "sterilized",
        db.Boolean,
        nullable=True,
    )

    microchipNumber = db.Column(
        "microchipNumber",
        db.String(100),
        nullable=True,
        unique=True,
    )

    photoUrl = db.Column(
        "photoUrl",
        db.Text,
        nullable=True,
    )

    allergies = db.Column(
        "allergies",
        db.Text,
        nullable=True,
    )

    chronicConditions = db.Column(
        "chronicConditions",
        db.Text,
        nullable=True,
    )

    publicToken = db.Column(
        "publicToken",
        db.String(128),
        nullable=False,
        unique=True,
        default=lambda: secrets.token_urlsafe(32),
    )

    status = db.Column(
        "status",
        db.String(20),
        nullable=False,
        server_default="ACTIVE",
    )

    note = db.Column(
        "note",
        db.Text,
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

    owner = db.relationship(
        "OwnerProfile",
        back_populates="pets",
        lazy="selectin",
    )

    species = db.relationship(
        "Species",
        foreign_keys=[speciesID],
        lazy="selectin",
    )

    breed = db.relationship(
        "Breed",
        primaryjoin=(
            "and_("
            "Pet.breedID == Breed.breedID, "
            "Pet.speciesID == Breed.speciesID"
            ")"
        ),
        foreign_keys=[breedID, speciesID],
        viewonly=True,
        lazy="selectin",
    )
