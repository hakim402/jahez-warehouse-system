import { BadRequestException } from '@nestjs/common';

export const MAX_QUANTITY = 2_147_483_647;
const MAX_MONEY_UNITS = 99_999_999_999_999n;
type MoneyScale = 2 | 4;

export function lineAmountInCents(qty: number, unitPrice: bigint | null, suppliedAmount: bigint | null): bigint | null {
  // Convert ten-thousandths to cents, rounding half up after multiplication.
  return unitPrice === null ? suppliedAmount : (BigInt(qty) * unitPrice + 50n) / 100n;
}

export function optionalDate(value: unknown): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new BadRequestException('Dates must use YYYY-MM-DD');
  }
  const date = new Date(`${value}T00:00:00.000Z`);
  if (Number.isNaN(date.getTime()) || date.getUTCFullYear() === 0 || date.toISOString().slice(0, 10) !== value) {
    throw new BadRequestException('Invalid calendar date');
  }
  return value;
}

export function parseMoney(value: unknown, scale: MoneyScale, label: string): bigint | null {
  if (value === undefined || value === null || value === '') return null;
  const text = typeof value === 'string' || typeof value === 'number' ? String(value).trim() : '';
  if (!/^\d+(\.\d+)?$/.test(text)) {
    throw new BadRequestException(`${label} must be a nonnegative decimal`);
  }
  const [rawWhole, fraction = ''] = text.split('.');
  const whole = rawWhole.replace(/^0+(?=\d)/, '');
  if (whole.length > 14 - scale || fraction.length > scale) {
    throw new BadRequestException(`${label} must fit within ${14 - scale} whole digits and ${scale} decimal places`);
  }
  return BigInt(`${whole}${fraction.padEnd(scale, '0')}`);
}

export function formatMoney(units: bigint | null, scale: MoneyScale, label: string): string | null {
  if (units === null) return null;
  if (units > MAX_MONEY_UNITS) {
    throw new BadRequestException(`${label} exceeds the maximum value`);
  }
  const digits = units.toString().padStart(scale + 1, '0');
  return `${digits.slice(0, -scale)}.${digits.slice(-scale)}`;
}
