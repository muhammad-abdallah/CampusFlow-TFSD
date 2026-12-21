package com.campusflow.backend.measurement;

/** Canonical units for the gateway contract; LIGHT_LUX requires a calibrated sensor. */
public enum MeasurementType {
    TEMPERATURE("C",-100,150), HUMIDITY("%",0,100), LIGHT_LUX("lux",0,Double.MAX_VALUE),
    LIGHT_RAW("raw",0,Double.MAX_VALUE);
    private final String unit;
    private final double minimum,maximum;
    MeasurementType(String unit,double minimum,double maximum) {
        this.unit=unit; this.minimum=minimum; this.maximum=maximum;
    }
    public String unit(){ return unit; }
    public boolean accepts(double value){ return Double.isFinite(value) && value>=minimum && value<=maximum; }
}
