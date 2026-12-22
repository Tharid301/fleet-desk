// เทสต์กติกาเลือกคัน (best fit) — สถานการณ์จากคอมเมนต์ของบริษัท ธ.ค. 2569
// ใช้: node tests/bestfit-test.mjs
import { bestFitCar, groupCars, groupKeyOf } from "../src/bestfit.mjs";

const city = (id, plate) => ({ id, plate, brand: "Honda", model: "City 1.0 Turbo SV (2020)", status: "available" });
const A = city("A", "1กก 1111"), B = city("B", "2กก 2222"), C = city("C", "3กก 3333"), D = city("D", "4กก 4444");
// แถวรายวันแบบ scheduleEvents
const day = (carId, date, startHour = 0, endHour = 24, bookingId = null) => ({ carId, date, startHour, endHour, bookingId });

let fail = 0;
const check = (name, got, want) => {
  const ok = got === want;
  if (!ok) fail++;
  console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : ` — ได้ ${got} ควรได้ ${want}`}`);
};

// A ว่างแค่วันที่ 10 (9 กับ 11 มีงาน) · B ว่างยาว 1–20 · C มีงานวันที่ 1 อย่างเดียว · D ไม่มีงานเลย
const events = [
  day("A", "2027-01-09"), day("A", "2027-01-11"),
  day("C", "2027-01-01"),
];
const units = [A, B, C, D];

check("งาน 1 วัน (10 ม.ค.) ลงคันที่ว่างพอดี 1 วัน",
  (bestFitCar(units, events, "2027-01-10", "00", "2027-01-10", "23") || {}).id, "A");

// A: หลังงานเหลือช่อง 38 ชม. ถึงงานวันที่ 9 · C: ก่อนงานเหลือช่อง 81 ชม. จากงานวันที่ 1 · B, D: โล่งทั้งเดือน
check("งาน 3 วัน (5–7 ม.ค.) ลงคันที่มีงานอยู่ใกล้ที่สุด ไม่ไปตัดคันที่ว่างโล่ง",
  (bestFitCar(units, events, "2027-01-05", "09", "2027-01-07", "09") || {}).id, "A");

check("ไม่มีคันที่ต่องานได้ → ยังเลือกคันที่มีงานอยู่บ้าง (C) ก่อนคันที่โล่ง (B, D)",
  (bestFitCar([B, C, D], events, "2027-01-05", "09", "2027-01-07", "09") || {}).id, "C");

check("คันที่ไม่มีงานเลยถูกเลือกเมื่อไม่มีทางอื่น",
  (bestFitCar([B, D], [], "2027-01-05", "09", "2027-01-07", "09") || {}).id, "B"); // เสมอกัน → เรียงตามทะเบียน

check("ทุกคันไม่ว่าง → null",
  bestFitCar([A], events, "2027-01-09", "09", "2027-01-09", "18"), null);

check("ชนเวลาเคลียรถ 1 ชม. หลังคืน → ไม่ว่าง",
  bestFitCar([A], [day("A", "2027-01-12", 10, 12)], "2027-01-12", "08", "2027-01-12", "10"), null);

check("แก้งานเดิม ไม่นับงานตัวเองเป็นงานที่ขวาง",
  (bestFitCar([A], [day("A", "2027-01-15", 9, 18, "bk1")], "2027-01-15", "09", "2027-01-15", "18", "bk1") || {}).id, "A");

check("รุ่นเดียวกันรวมเป็นการ์ดเดียว (ไม่สนช่องว่างซ้ำ/ตัวพิมพ์)",
  groupCars([A, { ...B, model: "City  1.0 Turbo SV (2020) " }, { id: "X", brand: "Toyota", model: "Vios", status: "available" }]).length, 2);

check("กุญแจรุ่นตรงกับฝั่งฐานข้อมูล", groupKeyOf({ brand: " Honda ", model: "City  1.0" }), "honda|city 1.0");

console.log(fail ? `\n${fail} ข้อไม่ผ่าน` : "\nbest fit: ผ่านทุกข้อ");
process.exit(fail ? 1 : 0);
