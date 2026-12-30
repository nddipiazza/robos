const rad = d => (d * Math.PI) / 180;
export const km = (lat1, lon1, lat2, lon2) => {
  const a = Math.sin(rad(lat2 - lat1) / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(rad(lon2 - lon1) / 2) ** 2;
  return Math.round(6371.0088 * 2 * Math.asin(Math.min(1, Math.sqrt(a))) * 10) / 10;
};
