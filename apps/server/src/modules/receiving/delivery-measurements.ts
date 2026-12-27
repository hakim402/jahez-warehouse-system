import { BadRequestException } from '@nestjs/common';

type Dimensions = { lengthCm: number | null; widthCm: number | null; heightCm: number | null; cartons: number };

export interface DeliveryMeasurements {
  cbmBasis: 'row_total' | 'per_carton' | 'per_carton_dimensions' | null;
  cbmValue: number | null;
  weightBasis: 'row_total' | 'per_carton' | null;
  weightValue: number | null;
}

export interface DeliveryGoods extends DeliveryMeasurements {
  position: number;
  material: string | null;
  shippingMark: string | null;
  carrierLabel: string | null;
  declaredCartons: number | null;
}

export function calculateCbm(line: Dimensions): number | null {
  if (line.lengthCm === null || line.widthCm === null || line.heightCm === null) return null;
  return rounded(line.lengthCm * line.widthCm * line.heightCm / 1_000_000 * line.cartons, 6, 1_000_000);
}

function rounded(value: number, scale: number, limit: number) {
  const result = Number(value.toFixed(scale));
  if (!Number.isFinite(result) || result < 0 || result >= limit) throw new BadRequestException('Measurement exceeds the allowed range');
  return result;
}

export function deliveryTotals(line: Dimensions, measures: DeliveryMeasurements) {
  const { cbmBasis, cbmValue, weightBasis, weightValue } = measures;
  const dimensions = cbmBasis === 'per_carton_dimensions';
  if ((cbmBasis !== null && !dimensions) !== (cbmValue !== null) || (weightBasis !== null) !== (weightValue !== null)) {
    throw new BadRequestException('Provide a measurement value and its matching basis together');
  }
  const cbm = dimensions ? calculateCbm(line) : cbmValue === null ? null :
    rounded(cbmValue * (cbmBasis === 'per_carton' ? line.cartons : 1), 6, 1_000_000);
  if (dimensions && cbm === null) throw new BadRequestException('Per-carton CBM calculation requires all three dimensions');
  const weightKg = weightValue === null ? null :
    rounded(weightValue * (weightBasis === 'per_carton' ? line.cartons : 1), 3, 1_000_000_000);
  return { cbm, weightKg };
}

export function measurementBasis(value: unknown, volume: true): DeliveryMeasurements['cbmBasis'];
export function measurementBasis(value: unknown, volume: false): DeliveryMeasurements['weightBasis'];
export function measurementBasis(value: unknown, volume: boolean) {
  if (value == null) return null;
  if (value === 'row_total' || value === 'per_carton' || (volume && value === 'per_carton_dimensions')) return value;
  throw new BadRequestException('Unsupported measurement basis');
}
