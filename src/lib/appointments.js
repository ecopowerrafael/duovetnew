import { compareIds } from './utils';

export const tryParseJsonValue = (value) => {
  if (typeof value !== 'string') return value;
  const raw = value.trim();
  if (!raw) return value;
  try {
    return JSON.parse(raw);
  } catch {
    return value;
  }
};

export const normalizeObjectValue = (value) => {
  const parsed = tryParseJsonValue(value);
  return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
};

export const normalizeArrayValue = (value) => {
  const parsed = tryParseJsonValue(value);
  return Array.isArray(parsed) ? parsed : [];
};

export const parseAppointmentMoneyValue = (value) => {
  if (typeof value === 'number') return Number.isFinite(value) ? value : 0;
  if (typeof value !== 'string') return 0;
  const raw = value.trim();
  if (!raw) return 0;

  let normalized = raw.replace(/\s/g, '').replace(/[^\d,.-]/g, '');
  const hasComma = normalized.includes(',');
  const hasDot = normalized.includes('.');

  if (hasComma && hasDot) {
    if (normalized.lastIndexOf(',') > normalized.lastIndexOf('.')) {
      normalized = normalized.replace(/\./g, '').replace(',', '.');
    } else {
      normalized = normalized.replace(/,/g, '');
    }
  } else if (hasComma) {
    normalized = normalized.replace(',', '.');
  }

  const parsed = Number(normalized);
  return Number.isFinite(parsed) ? parsed : 0;
};

export const getAppointmentProceduresTotal = (appointmentItem) => {
  const procedures = normalizeArrayValue(appointmentItem?.procedures);
  const computedTotal = procedures.reduce(
    (sum, procedure) => sum + parseAppointmentMoneyValue(procedure?.value),
    0
  );

  return computedTotal > 0
    ? computedTotal
    : parseAppointmentMoneyValue(appointmentItem?.total_procedures);
};

export const getAppointmentMedicationsTotal = (appointmentItem) => {
  const medications = normalizeArrayValue(appointmentItem?.medications);
  const computedTotal = medications.reduce((sum, medication) => {
    const unitPrice = parseAppointmentMoneyValue(medication?.price ?? medication?.value);
    const quantity = parseAppointmentMoneyValue(medication?.quantity);
    const safeQuantity = quantity > 0 ? quantity : 1;
    return sum + (unitPrice * safeQuantity);
  }, 0);

  return computedTotal > 0
    ? computedTotal
    : parseAppointmentMoneyValue(appointmentItem?.total_medications);
};

export const parseAnimalIdsField = (value) => {
  if (Array.isArray(value)) return value.filter((item) => item !== null && item !== undefined && String(item).trim() !== '');
  if (value === null || value === undefined) return [];
  if (typeof value === 'number') return [value];
  if (typeof value === 'object') {
    if (value.id !== undefined && value.id !== null) return [value.id];
    if (value._id !== undefined && value._id !== null) return [value._id];
    return [];
  }
  const raw = String(value).trim();
  if (!raw) return [];
  if (raw.startsWith('{') && raw.endsWith('}')) {
    return raw
      .slice(1, -1)
      .split(',')
      .map((item) => item.trim().replace(/^"(.*)"$/, '$1').replace(/^'(.*)'$/, '$1'))
      .filter(Boolean);
  }
  if (raw.startsWith('[') && raw.endsWith(']')) {
    const parsed = tryParseJsonValue(raw);
    if (Array.isArray(parsed)) {
      return parsed
        .map((item) => (item === null || item === undefined ? '' : String(item).trim()))
        .filter(Boolean);
    }
    return [];
  }
  if (raw.includes(',')) {
    return raw
      .split(',')
      .map((item) => item.trim().replace(/^"(.*)"$/, '$1').replace(/^'(.*)'$/, '$1'))
      .filter(Boolean);
  }
  return [raw];
};

export const getAppointmentAnimalIds = (appointmentItem) => {
  if (!appointmentItem) return [];
  const values = [
    ...parseAnimalIdsField(appointmentItem.animal_ids),
    ...parseAnimalIdsField(appointmentItem.animalIds),
    appointmentItem.animal_id,
    appointmentItem.animalId
  ];
  const normalized = values
    .map((item) => (item === null || item === undefined ? '' : String(item).trim()))
    .filter(Boolean);
  return [...new Set(normalized)];
};

export const includesAnimalInAppointment = (appointmentItem, animalId) => {
  if (!appointmentItem || !animalId) return false;
  return getAppointmentAnimalIds(appointmentItem).some((itemId) => compareIds(itemId, animalId));
};

export const getAppointmentClientId = (appointmentItem) => {
  return getRecordClientId(appointmentItem);
};

export const getRecordClientId = (recordItem) => {
  if (!recordItem || typeof recordItem !== 'object') return null;
  return (
    recordItem.client_id ||
    recordItem.clientId ||
    recordItem.id_client ||
    recordItem.owner_id ||
    recordItem.ownerId ||
    recordItem.client?.id ||
    recordItem.client?._id ||
    recordItem.owner?.id ||
    recordItem.owner?._id ||
    null
  );
};

export const getAppointmentPropertyId = (appointmentItem) => {
  return getRecordPropertyId(appointmentItem);
};

export const getRecordPropertyId = (recordItem) => {
  if (!recordItem || typeof recordItem !== 'object') return null;
  return (
    recordItem.property_id ||
    recordItem.propertyId ||
    recordItem.id_property ||
    recordItem.property?.id ||
    recordItem.property?._id ||
    null
  );
};

export const normalizeAppointmentForAnalysis = (appointmentItem) => {
  if (!appointmentItem || typeof appointmentItem !== 'object') return null;
  const procedures = normalizeArrayValue(appointmentItem.procedures);
  const medications = normalizeArrayValue(appointmentItem.medications);
  const photos = normalizeArrayValue(appointmentItem.photos);
  const total_procedures = getAppointmentProceduresTotal({
    ...appointmentItem,
    procedures
  });
  const total_medications = getAppointmentMedicationsTotal({
    ...appointmentItem,
    medications
  });
  const displacement_cost = parseAppointmentMoneyValue(appointmentItem.displacement_cost);
  const storedTotalAmount = parseAppointmentMoneyValue(appointmentItem.total_amount);
  const hasDetailedValues = procedures.length > 0 || medications.length > 0 || displacement_cost > 0;

  return {
    ...appointmentItem,
    client_id: getAppointmentClientId(appointmentItem),
    property_id: getAppointmentPropertyId(appointmentItem),
    animal_ids: getAppointmentAnimalIds(appointmentItem),
    procedures,
    medications,
    photos,
    total_procedures,
    total_medications,
    total_amount: hasDetailedValues
      ? total_procedures + total_medications + displacement_cost
      : storedTotalAmount,
    reproductive_data: normalizeObjectValue(appointmentItem.reproductive_data),
    andrological_data: normalizeObjectValue(appointmentItem.andrological_data),
    consultoria_data: normalizeObjectValue(appointmentItem.consultoria_data)
  };
};
