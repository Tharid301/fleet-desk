/* ================= รุ่นเดียวกัน + เลือกคันที่ต่องานพอดี (best fit) =================
 * ร้านมีรถรุ่นเดียวกันหลายคัน (เช่น City 4 คัน) → ลูกค้าจองเป็น "รุ่น" แล้วระบบเลือก "คัน" ให้
 * โดยใส่งานไว้คันที่มีงานอยู่ติดกันก่อน ช่องว่างยาวๆ ของคันอื่นจะได้เก็บไว้รับงานยาว
 * ฝั่งฐานข้อมูลใช้กติกาเดียวกัน: supabase/06_best_fit_booking.sql
 * เทสต์: tests/bestfit-test.mjs */

// ต้องตรงกับ vehicle_group_key() ในฐานข้อมูล
export const groupKeyOf = (c) => `${(c.brand || "").trim()}|${(c.model || "").trim()}`.replace(/\s+/g, " ").toLowerCase();

export function groupCars(cars) {
  const byKey = {};
  cars.forEach((c) => {
    const k = groupKeyOf(c);
    if (!byKey[k]) byKey[k] = { ...c, id: `grp:${k}`, units: [] };
    byKey[k].units.push(c);
  });
  return Object.values(byKey).map((g) => ({ ...g, status: g.units.some((u) => u.status === "available") ? "available" : g.units[0].status }));
}

const absHour = (date, hour) => Math.round(Date.UTC(+date.slice(0, 4), +date.slice(5, 7) - 1, +date.slice(8, 10)) / 86400000) * 24 + hour;

// คืนคันที่ว่างตลอดช่วง [รับรถ, คืนรถ + เวลาเคลียรถ) และช่องว่างก่อน+หลังรวมน้อยที่สุด · ไม่มีคันว่าง = null
// events = แถวรายวันแบบ scheduleEvents ({ carId, date, startHour, endHour, bookingId? })
// excludeBookingId: ตอนแก้งานเดิม ไม่นับงานตัวเองเป็นงานที่ขวาง
export function bestFitCar(units, events, startDate, startTime, endDate, endTime, excludeBookingId, bufferHours = 1) {
  if (!startDate || !endDate) return null;
  const s = absHour(startDate, parseInt(startTime || "0", 10));
  const e = absHour(endDate, parseInt(endTime || "0", 10)) + bufferHours;
  let best = null;
  for (const u of units) {
    const busy = events
      .filter((ev) => ev.carId === u.id && (!excludeBookingId || ev.bookingId !== excludeBookingId))
      .map((ev) => [absHour(ev.date, ev.startHour), absHour(ev.date, ev.endHour)]);
    if (busy.some(([a, b]) => a < e && b > s)) continue;
    const before = busy.filter(([, b]) => b <= s).map(([, b]) => s - b);
    const after = busy.filter(([a]) => a >= e).map(([a]) => a - e);
    // คันที่ยังไม่มีงานเลยได้คะแนนสูงสุด → ถูกเลือกท้ายสุด
    const score = (before.length ? Math.min(...before) : 1e6) + (after.length ? Math.min(...after) : 1e6);
    if (!best || score < best.score || (score === best.score && String(u.plate) < String(best.car.plate))) best = { car: u, score };
  }
  return best ? best.car : null;
}
