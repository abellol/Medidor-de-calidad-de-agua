import re
import queue
import socket
import threading
import tkinter as tk
from datetime import datetime

try:
    import ctypes
    ctypes.windll.shcore.SetProcessDpiAwareness(1)
except Exception:
    pass

MAC = "98:DA:60:10:0F:BB"
CANAL = 1
PREGUNTA = "¿Agua potable?"
LIMITE_TURBIDEZ = 5.0
LINEAS_LCD = 4

FONDO = "#0f172a"
TARJETA = "#1e293b"
TEXTO = "#f1f5f9"
GRIS = "#94a3b8"
AZUL = "#38bdf8"
AMARILLO = "#fbbf24"
VERDE = "#22c55e"
ROJO = "#ef4444"
LETRA = "Segoe UI"
MONO = "Consolas"

class Monitor:
    def __init__(self, ventana):
        self.ventana = ventana
        self.sock = None
        self.conectado = False
        self.cola = queue.Queue()
        self.buffer = ""
        self.lcd = []
        self.fpga_manda_resultado = False
        self.fpga_manda_turbia = False

        ventana.title("Medidor de Calidad de Agua")
        ventana.configure(bg=FONDO, padx=25, pady=20)
        ventana.minsize(900, 650)

        arriba = tk.Frame(ventana, bg=FONDO)
        arriba.pack(fill="x")
        tk.Label(arriba, text="Medidor de Calidad de Agua", bg=FONDO, fg=TEXTO,
                 font=(LETRA, 20, "bold")).pack(side="left")
        self.lbl_estado = tk.Label(arriba, text="● Desconectado", bg=FONDO, fg=GRIS,
                                   font=(LETRA, 11, "bold"))
        self.lbl_estado.pack(side="right")

        barra = tk.Frame(ventana, bg=TARJETA, padx=15, pady=10)
        barra.pack(fill="x", pady=15)
        tk.Label(barra, text="MAC del HC-06:", bg=TARJETA, fg=GRIS, font=(LETRA, 11)).pack(side="left")
        self.entrada_mac = tk.Entry(barra, bg=FONDO, fg=TEXTO, insertbackground=TEXTO,
                                    relief="flat", font=(MONO, 12), width=20, highlightthickness=0)
        self.entrada_mac.insert(0, MAC)
        self.entrada_mac.pack(side="left", padx=10, ipady=4)
        self.boton = tk.Button(barra, text="Conectar", command=self.conectar_o_desconectar,
                               bg="#2563eb", fg="white", activebackground="#1d4ed8",
                               activeforeground="white", relief="flat", cursor="hand2",
                               font=(LETRA, 11, "bold"), padx=20, pady=4)
        self.boton.pack(side="left")

        fila = tk.Frame(ventana, bg=FONDO)
        fila.pack(fill="x")
        for i in range(3):
            fila.columnconfigure(i, weight=1, uniform="t")
        self.val_ph, self.info_ph = self.tarjeta(fila, 0, "pH", AZUL)
        self.val_tur, self.info_tur = self.tarjeta(fila, 1, "¿Agua turbia?", TEXTO)
        self.val_res, self.info_res = self.tarjeta(fila, 2, PREGUNTA, TEXTO)

        tk.Label(ventana, text="Pantalla LCD", bg=FONDO, fg=GRIS,
                 font=(LETRA, 11, "bold")).pack(anchor="w", pady=(20, 5))
        marco_lcd = tk.Frame(ventana, bg="#020617", padx=10, pady=10)
        marco_lcd.pack(anchor="w")
        self.lbl_lcd = tk.Label(marco_lcd, text="", bg="#1d4ed8", fg="white", width=16, height=LINEAS_LCD,
                                font=(MONO, 24, "bold"), justify="left", anchor="w",
                                padx=15, pady=10)
        self.lbl_lcd.pack()

        tk.Label(ventana, text="Datos recibidos", bg=FONDO, fg=GRIS,
                 font=(LETRA, 11, "bold")).pack(anchor="w", pady=(20, 5))
        self.terminal = tk.Text(ventana, height=8, bg="#020617", fg="#cbd5e1", relief="flat",
                                font=(MONO, 10), padx=10, pady=8, state="disabled",
                                highlightthickness=0)
        self.terminal.pack(fill="both", expand=True)
        self.terminal.tag_config("hora", foreground="#475569")
        self.terminal.tag_config("aviso", foreground=AZUL)
        self.terminal.tag_config("error", foreground=ROJO)

        self.escribir("Escribe la MAC y dale Conectar.", "aviso")
        self.revisar_cola()

    def tarjeta(self, padre, columna, titulo, color):
        marco = tk.Frame(padre, bg=TARJETA, padx=20, pady=15)
        marco.grid(row=0, column=columna, sticky="nsew", padx=(0 if columna == 0 else 8, 0))
        tk.Label(marco, text=titulo, bg=TARJETA, fg=GRIS, font=(LETRA, 12)).pack(anchor="w")
        valor = tk.Label(marco, text="--", bg=TARJETA, fg=color, font=(LETRA, 44, "bold"))
        valor.pack(anchor="w")
        info = tk.Label(marco, text=" ", bg=TARJETA, fg=GRIS, font=(LETRA, 11))
        info.pack(anchor="w")
        return valor, info

    def conectar_o_desconectar(self):
        if self.conectado:
            self.desconectar()
            return
        mac = self.entrada_mac.get().strip()
        self.lbl_estado.config(text="● Conectando...", fg=AMARILLO)
        self.boton.config(state="disabled")
        self.escribir(f"Conectando a {mac}...", "aviso")
        threading.Thread(target=self.hilo_bluetooth, args=(mac,), daemon=True).start()

    def hilo_bluetooth(self, mac):
        try:
            s = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM)
            s.settimeout(10)
            s.connect((mac, CANAL))
            s.settimeout(0.5)
        except OSError as e:
            self.cola.put(("error", f"No se pudo conectar: {e}"))
            return
        self.sock = s
        self.cola.put(("conectado", None))
        while True:
            try:
                datos = s.recv(1024)
            except socket.timeout:
                continue
            except OSError:
                break
            if not datos:
                break
            self.cola.put(("datos", datos.decode("latin-1")))
        self.cola.put(("fin", None))

    def desconectar(self):
        self.conectado = False
        if self.sock:
            self.sock.close()
            self.sock = None

    def revisar_cola(self):
        while not self.cola.empty():
            tipo, dato = self.cola.get()
            if tipo == "conectado":
                self.conectado = True
                self.lbl_estado.config(text="● Conectado", fg=VERDE)
                self.boton.config(text="Desconectar", bg=ROJO, activebackground="#b91c1c", state="normal")
                self.escribir("Conectado :)", "aviso")
            elif tipo == "datos":
                self.buffer += dato.replace("\r", "\n")
                while "\n" in self.buffer:
                    linea, self.buffer = self.buffer.split("\n", 1)
                    self.procesar(linea)
            elif tipo in ("error", "fin"):
                if tipo == "error":
                    self.escribir(dato, "error")
                else:
                    self.escribir("Desconectado.", "aviso")
                self.conectado = False
                self.lbl_estado.config(text="● Desconectado", fg=GRIS)
                self.boton.config(text="Conectar", bg="#2563eb", activebackground="#1d4ed8", state="normal")
        self.ventana.after(50, self.revisar_cola)

    def procesar(self, linea):
        linea = linea.strip()
        if not linea:
            return
        self.escribir(linea)

        self.lcd = (self.lcd + [linea])[-LINEAS_LCD:]
        ancho = max(16, max(len(l) for l in self.lcd))
        self.lbl_lcd.config(text="\n".join(self.lcd), width=ancho)

        ph = re.search(r"ph\s*[:=]?\s*(\d+[.,]?\d*)", linea, re.I)
        tur = re.search(r"tur\w*\s*[:=]?\s*(\d+[.,]?\d*)", linea, re.I)\
            or re.search(r"(\d+[.,]?\d*)\s*ntu", linea, re.I)
        texto = linea.lower()

        if ph:
            valor = float(ph.group(1).replace(",", "."))
            self.val_ph.config(text=f"{valor:.2f}")
            tipo = "Ácido" if valor < 6.8 else "Básico" if valor > 7.2 else "Neutro"
            self.info_ph.config(text=tipo)

        if tur:
            valor = float(tur.group(1).replace(",", "."))
            if not self.fpga_manda_turbia:
                self.mostrar_turbia(valor > LIMITE_TURBIDEZ, f"calculado (> {LIMITE_TURBIDEZ:g} NTU)")
            if not self.fpga_manda_resultado:
                self.mostrar_resultado(valor <= LIMITE_TURBIDEZ, f"calculado (≤ {LIMITE_TURBIDEZ:g} NTU)")

        if re.search(r"turbi[ao]", texto):
            self.fpga_manda_turbia = True
            self.mostrar_turbia(not re.search(r"\bno\b", texto), "según la FPGA")

        if "potable" in texto or "apta" in texto:
            self.fpga_manda_resultado = True
            potable = not re.search(r"\bno\b", texto)
            self.mostrar_resultado(potable, "según la FPGA")

    def mostrar_turbia(self, turbia, nota):
        if turbia:
            self.val_tur.config(text="SÍ", fg=ROJO)
        else:
            self.val_tur.config(text="NO", fg=VERDE)
        self.info_tur.config(text=nota)

    def mostrar_resultado(self, potable, nota):
        if potable:
            self.val_res.config(text="SÍ", fg=VERDE)
        else:
            self.val_res.config(text="NO", fg=ROJO)
        self.info_res.config(text=nota)

    def escribir(self, texto, tag=None):
        self.terminal.config(state="normal")
        self.terminal.insert("end", datetime.now().strftime("%H:%M:%S  "), "hora")
        self.terminal.insert("end", texto + "\n", tag)
        self.terminal.config(state="disabled")
        self.terminal.see("end")

ventana = tk.Tk()
app = Monitor(ventana)
ventana.protocol("WM_DELETE_WINDOW", lambda: (app.desconectar(), ventana.destroy()))
ventana.mainloop()
