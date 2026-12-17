-- Chạy sau: 033_vaccination_courses_reminders.sql.
BEGIN;
DO $seed$
DECLARE
    item RECORD;
    current_row medical.vaccines%ROWTYPE;
    species_id BIGINT;
    matched INTEGER;
    inserted INTEGER := 0;
    configured INTEGER := 0;
BEGIN
    PERFORM pg_advisory_xact_lock(20261217, 3401);
    LOCK TABLE medical.vaccines IN SHARE ROW EXCLUSIVE MODE;
    FOR item IN SELECT * FROM (VALUES
        ('Nobivac DHPPi','Chó','Care, viêm gan truyền nhiễm, Parvovirus và phó cúm ở chó.',2,'[28]'::jsonb,NULL::INTEGER),
        ('Nobivac L4','Chó','Bệnh Leptospira ở chó: các nhóm Canicola, Icterohaemorrhagiae, Australis và Grippotyphosa.',2,'[28]'::jsonb,365),
        ('Nobivac Tricat Trio','Mèo','Giảm bạch cầu ở mèo (FPLV), bệnh do herpesvirus ở mèo (FHV-1) và calicivirus ở mèo (FCV).',2,'[28]'::jsonb,NULL::INTEGER),
        ('Nobivac Ducat','Mèo','Viêm mũi khí quản do herpesvirus ở mèo (FHV-1) và bệnh do calicivirus ở mèo (FCV).',2,'[28]'::jsonb,365)
    ) AS data(vaccine_name,species_name,diseases,dose_count,intervals,booster_days)
    LOOP
        SELECT "speciesID" INTO species_id FROM medical.species WHERE name=item.species_name AND "isActive";
        IF species_id IS NULL THEN RAISE EXCEPTION 'Thiếu loài % đang hoạt động. Chưa chèn dữ liệu.',item.species_name; END IF;
        SELECT count(*) INTO matched FROM medical.vaccines WHERE lower(trim(name))=lower(item.vaccine_name);
        IF matched>1 THEN RAISE EXCEPTION 'Tên % có nhiều bản ghi. Đối chiếu danh mục trước; không tự gộp.',item.vaccine_name; END IF;
        SELECT * INTO current_row FROM medical.vaccines WHERE lower(trim(name))=lower(item.vaccine_name) FOR UPDATE;
        IF NOT FOUND THEN
            INSERT INTO medical.vaccines(name,manufacturer,"targetDisease","recommendedIntervalDays","isActive",
                "stockProductID","speciesID","primaryDoseCount","primaryIntervals","boosterIntervalDays")
            VALUES(item.vaccine_name,'MSD Animal Health',item.diseases,28,true,NULL,species_id,
                item.dose_count,item.intervals,item.booster_days);
            inserted:=inserted+1;
        ELSIF current_row.manufacturer IS NOT NULL AND lower(trim(current_row.manufacturer))<>'msd animal health' THEN
            RAISE EXCEPTION 'Nhà sản xuất của % không khớp MSD Animal Health. Không ghi đè.',item.vaccine_name;
        ELSIF current_row."primaryDoseCount"=1 AND current_row."primaryIntervals"='[]'::jsonb
            AND current_row."boosterIntervalDays" IS NULL AND current_row."recommendedIntervalDays" IS NULL
            AND (current_row."speciesID" IS NULL OR current_row."speciesID"=species_id)
            AND NOT EXISTS(SELECT 1 FROM medical."vaccinationCourses" WHERE "vaccineID"=current_row."vaccineID") THEN
            UPDATE medical.vaccines SET manufacturer='MSD Animal Health',"speciesID"=species_id,
                "primaryDoseCount"=item.dose_count,"primaryIntervals"=item.intervals,
                "boosterIntervalDays"=item.booster_days,"recommendedIntervalDays"=28
            WHERE "vaccineID"=current_row."vaccineID";
            configured:=configured+1;
        ELSE
            RAISE NOTICE 'Giữ nguyên % đã có cấu hình/đợt tiêm; không ghi đè.',item.vaccine_name;
        END IF;
    END LOOP;
    RAISE NOTICE 'Thêm % vaccine, bổ sung lịch cho % vaccine chưa cấu hình. Không tạo lô, tồn kho hoặc mũi đã tiêm.',inserted,configured;
END;
$seed$;
COMMIT;

SELECT v."vaccineID",v.name,v.manufacturer,s.name AS "loai",v."targetDisease",
    v."primaryDoseCount",v."primaryIntervals",v."boosterIntervalDays",v."stockProductID",v."isActive"
FROM medical.vaccines v LEFT JOIN medical.species s ON s."speciesID"=v."speciesID"
WHERE v.name IN ('Nobivac DHPPi','Nobivac L4','Nobivac Tricat Trio','Nobivac Ducat') ORDER BY v."vaccineID";
