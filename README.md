# Medidor de calidad de agua

Proyecto final de **Electrónica Digital I** · Universidad Nacional de Colombia.

Sistema implementado en una **FPGA Cyclone IV** que mide la calidad del agua mediante dos parametros (**pH** y **turbidez**), decide si es potable según la norma colombiana y reporta el resultado em tiempo real.

## Visita el sitio del proyecto

Todo el informe está en la página web:

**[abellol.github.io/Medidor-de-calidad-de-agua](https://abellol.github.io/Medidor-de-calidad-de-agua/)**

## Autores

| Nombre | Correo |
|---|---|
| Nicole González Fajardo| nigonzalezf@unal.edu.co |
| Alejandro Bello León| abellol@unal.edu.co |

## Descripción

El medidor combina una sonda analógica de pH, leída por un ADC ADS1115 de 16 bits, con un sensor de turbidez de salida digital. Una máquina de estados (FSM) coordina el ciclo completo: medir, calcular el pH, mostrarlo en el LCD y enviarlo por Bluetooth.

Criterio de potabilidad utilizado:

- pH entre 6.5 y 9.
- Turbidez menor a 2 NTU.

## Contenido del repositorio

| Carpeta / archivo | Descripción |
|---|---|
| [`verilog_modules/`](verilog_modules/) | Módulos en Verilog del diseño: FSM general, controlador del ADS1115, cálculo de pH, controlador del LCD, maestro I2C, UART y controlador Bluetooth. |
| [`scripts/bluetooth_monitor.py`](scripts/bluetooth_monitor.py) | Script que se conecta al módulo HC-06 y muestra en pantalla las mediciones de pH y turbidez recibidas por Bluetooth. |
| [`pics/`](pics/) | Fotos del montaje y video del funcionamiento. |
| [`comps/`](comps/) | Fotos de los componentes. (Para la web del proyecto únicamente)|
| [`index.html`](index.html) | Código de la página web del proyecto. |
| [`modelos_3d/`](modelos_3d/) | Modelados 3D del proyecto (Primera prueba) |
