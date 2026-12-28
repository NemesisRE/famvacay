-- Brings the migration history back in line with schema.prisma (indexes, defaults, join table key)
-- AlterTable
ALTER TABLE "FamilyMember" ALTER COLUMN "role" SET DEFAULT 'MEMBER';

-- AlterTable
ALTER TABLE "FamilyProfile" ALTER COLUMN "originAirports" SET DEFAULT ARRAY[]::TEXT[];

-- AlterTable
ALTER TABLE "Place" ALTER COLUMN "updatedAt" DROP DEFAULT;

-- AlterTable
ALTER TABLE "TripSearch" ALTER COLUMN "updatedAt" DROP DEFAULT;

-- AlterTable
ALTER TABLE "_PlaceToTripSearch" ADD CONSTRAINT "_PlaceToTripSearch_AB_pkey" PRIMARY KEY ("A", "B");

-- DropIndex
DROP INDEX "_PlaceToTripSearch_AB_unique";

-- CreateIndex
CREATE INDEX "Account_userId_idx" ON "Account"("userId");

-- CreateIndex
CREATE INDEX "Authenticator_userId_idx" ON "Authenticator"("userId");

-- CreateIndex
CREATE INDEX "Session_userId_idx" ON "Session"("userId");

