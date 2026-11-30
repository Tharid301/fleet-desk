-- ============================================================
-- Fleet Desk — 05: กัน Supabase แพ็กเกจฟรีพักโปรเจกต์ (เสริมแรง)
-- ============================================================
-- รันหลัง 04_booking_notify.sql · ปลอดภัยที่จะรันซ้ำ
--
-- ทำไมต้องมี: การอ่านข้อมูลวันละครั้ง (GitHub Actions) ยังไม่พอ — 29 พ.ย. 2569
-- Supabase ส่งเมลว่า "not seen sufficient activity" จึงเปลี่ยนเป็น "เขียน" ลงฐานข้อมูลจริง
-- ทุก 6 ชั่วโมง ผ่านฟังก์ชัน keepalive()
--
-- ตารางนี้เก็บแค่เวลา ไม่มีข้อมูลลูกค้า · ลบแถวเก่ากว่า 30 วันทิ้งเองทุกครั้งที่เรียก
-- ============================================================

create table if not exists keepalive_log (
  id      bigserial primary key,
  at      timestamptz not null default now(),
  source  text
);

-- เปิด RLS แต่ไม่มี policy = ไม่มีใครอ่าน/เขียนตารางนี้ตรงๆ ได้ ต้องผ่าน keepalive() เท่านั้น
alter table keepalive_log enable row level security;

create or replace function keepalive(p_source text default 'github')
returns timestamptz language plpgsql security definer set search_path = public as $$
begin
  insert into keepalive_log (source) values (left(coalesce(p_source, 'github'), 40));
  delete from keepalive_log where at < now() - interval '30 days';
  return now();
end $$;

revoke all on function keepalive(text) from public;
grant execute on function keepalive(text) to anon, authenticated;


-- ============================================================
-- เสร็จแล้ว — ถ้าขึ้น "Success. No rows returned" = สำเร็จ
-- ดูประวัติ: select * from keepalive_log order by at desc limit 10;
-- ============================================================
