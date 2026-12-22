-- ============================================================
-- Fleet Desk — 06: ลูกค้าจอง "รุ่น" ระบบเลือก "คัน" ที่ต่องานพอดีที่สุดให้
-- ============================================================
-- รันหลัง 05_keepalive.sql · ปลอดภัยที่จะรันซ้ำ
--
-- ปัญหา (คอมเมนต์จากบริษัท ธ.ค. 2569):
--   มี City 4 คัน ถ้าปล่อยให้ลูกค้าเลือกคันเอง ลูกค้าจะไปลงคันที่ว่างยาวๆ
--   ช่องว่างถูกตัดเป็นท่อน งานยาวที่เข้ามาทีหลังจะไม่มีคันไหนรับได้
--   ร้านอยากให้งานลงคันที่ "มีงานติดกัน" ก่อน — งาน 1 วันลงช่องที่ว่างพอดี 1 วัน
--
-- วิธี (best fit):
--   ลูกค้าเลือกรุ่น (ส่งรหัสรถคันไหนก็ได้ในรุ่นนั้นมา)
--   → ดูทุกคันในรุ่นเดียวกันที่ว่างตลอดช่วง
--   → คะแนน = ช่องว่างก่อนงานนี้ + ช่องว่างหลังงานนี้ (นับถึงงานก่อน/หลังของคันนั้น)
--   → เลือกคันที่คะแนนน้อยที่สุด = ต่องานพอดีที่สุด · คันที่ยังไม่มีงานเลยถูกเลือกท้ายสุด
--   → ถ้ามีคนจองตัดหน้า (ชน bookings_no_overlap) ลองคันถัดไปให้เอง
--
-- "รุ่นเดียวกัน" = ยี่ห้อ + รุ่น ตรงกัน (ไม่สนตัวพิมพ์เล็ก/ใหญ่ และช่องว่างซ้ำ)
--   → รถหลายคันรุ่นเดียวกันต้องกรอกช่อง "ยี่ห้อ" และ "รุ่น" ให้เหมือนกันทุกตัวอักษร
-- ============================================================

create or replace function vehicle_group_key(p_brand text, p_model text)
returns text language sql immutable as $$
  select lower(regexp_replace(trim(coalesce(p_brand, '')) || '|' || trim(coalesce(p_model, '')), '\s+', ' ', 'g'));
$$;

create or replace function submit_booking_request(
  p_vehicle_id        uuid,
  p_start_at          timestamptz,
  p_end_at            timestamptz,
  p_first_name        text,
  p_last_name         text,
  p_phone             text,
  p_email             text,
  p_pickup_location   text,
  p_return_location   text,
  p_travel_ticket_path    text,
  p_reservation_slip_path text,
  p_terms_accepted    boolean,
  p_notes             text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rep   vehicles%rowtype;
  v_group text;
  v_cand  record;
  v_id    uuid;
begin
  -- ข้อมูลผู้จอง
  if coalesce(trim(p_first_name), '') = '' or coalesce(trim(p_phone), '') = '' then
    raise exception 'กรุณากรอกชื่อและเบอร์โทร';
  end if;
  if length(p_first_name) > 100 or length(coalesce(p_last_name, '')) > 100
     or length(p_phone) > 30 or length(coalesce(p_email, '')) > 200
     or length(coalesce(p_notes, '')) > 2000 then
    raise exception 'ข้อมูลยาวเกินกำหนด';
  end if;

  -- เงื่อนไขบังคับ 3 ข้อ
  if p_terms_accepted is not true then
    raise exception 'กรุณารับทราบเงื่อนไขการเช่าก่อนส่งคำขอ';
  end if;
  if p_travel_ticket_path is null or p_reservation_slip_path is null then
    raise exception 'กรุณาแนบตั๋วเดินทางและสลิปมัดจำ';
  end if;
  if p_travel_ticket_path not like 'public-uploads/%'
     or p_reservation_slip_path not like 'public-uploads/%'
     or not exists (select 1 from storage.objects
                    where bucket_id = 'documents' and name = p_travel_ticket_path)
     or not exists (select 1 from storage.objects
                    where bucket_id = 'documents' and name = p_reservation_slip_path) then
    raise exception 'ไม่พบไฟล์ที่แนบ กรุณาอัปโหลดใหม่';
  end if;

  -- เวลา
  if p_end_at <= p_start_at then
    raise exception 'เวลาคืนรถต้องหลังเวลารับรถ';
  end if;
  if p_start_at < now() then
    raise exception 'เวลารับรถต้องเป็นเวลาในอนาคต';
  end if;

  -- รุ่นที่ลูกค้าเลือก
  select * into v_rep from vehicles where id = p_vehicle_id;
  if not found then
    raise exception 'รถรุ่นนี้ไม่เปิดให้จองในขณะนี้';
  end if;
  v_group := vehicle_group_key(v_rep.brand, v_rep.model);

  -- ไล่ทุกคันในรุ่นเดียวกัน เรียงจาก "ต่องานพอดีที่สุด"
  for v_cand in
    with cand as (
      select v.*,
        greatest(
          (select max(b.blocked_until) from bookings b
            where b.vehicle_id = v.id and b.status in ('pending','active') and b.blocked_until <= p_start_at),
          (select max(e.end_at) from schedule_events e
            where e.vehicle_id = v.id and e.booking_id is null and e.end_at <= p_start_at)
        ) as prev_end,
        least(
          (select min(b.start_at) from bookings b
            where b.vehicle_id = v.id and b.status in ('pending','active') and b.start_at >= p_end_at + interval '1 hour'),
          (select min(e.start_at) from schedule_events e
            where e.vehicle_id = v.id and e.booking_id is null and e.start_at >= p_end_at + interval '1 hour')
        ) as next_start
      from vehicles v
      where vehicle_group_key(v.brand, v.model) = v_group
        and v.is_active and v.status <> 'maintenance'
        -- งานที่ลงในปฏิทินเอง (ซ่อม ล้าง ฯลฯ) ไม่อยู่ใน bookings_no_overlap จึงตรวจแยก
        and not exists (
          select 1 from schedule_events e
          where e.vehicle_id = v.id and e.booking_id is null
            and tstzrange(e.start_at, e.end_at, '[)') && tstzrange(p_start_at, p_end_at + interval '1 hour', '[)')
        )
    )
    select *,
      coalesce(extract(epoch from p_start_at - prev_end), 1e9)
      + coalesce(extract(epoch from next_start - (p_end_at + interval '1 hour')), 1e9) as gap_score
    from cand
    order by gap_score, plate
  loop
    begin
      insert into bookings (
        vehicle_id, first_name, last_name, phone, email,
        status, booking_source, start_at, end_at,
        pickup_location, return_location,
        reservation_deposit, security_deposit,
        travel_ticket_url, reservation_slip_url,
        terms_accepted_at, notes
      ) values (
        v_cand.id, trim(p_first_name), nullif(trim(p_last_name), ''), trim(p_phone), nullif(trim(p_email), ''),
        'pending', 'customer', p_start_at, p_end_at,
        p_pickup_location, p_return_location,
        v_cand.reservation_deposit, v_cand.security_deposit,
        p_travel_ticket_path, p_reservation_slip_path,
        now(), p_notes
      )
      returning id into v_id;
      return v_id;
    exception when exclusion_violation then
      -- คันนี้มีงานทับช่วงนี้แล้ว → ลองคันถัดไป
      null;
    end;
  end loop;

  raise exception 'ช่วงเวลานี้รถรุ่นนี้ถูกจองเต็มแล้ว กรุณาเลือกเวลาอื่น';
end $$;

comment on function submit_booking_request is
  'ช่องทางเดียวที่ลูกค้า (ไม่ล็อกอิน) สร้างการจองได้ · เลือกคันในรุ่นแบบ best fit · คืนแค่รหัสการจอง';

revoke all on function submit_booking_request from public;
grant execute on function submit_booking_request to anon, authenticated;


-- ============================================================
-- เสร็จแล้ว — ถ้าขึ้น "Success. No rows returned" = สำเร็จ
-- ============================================================
