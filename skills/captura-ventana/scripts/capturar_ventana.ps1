<#
.SYNOPSIS
  Enfoca una ventana del escritorio (por titulo, programa o handle), opcionalmente
  le envia teclas y clics de mouse, y guarda una captura PNG de esa ventana o de
  la pantalla completa.

.EXAMPLE
  # Ver que ventanas hay, incluidas las secundarias y los dialogos
  .\capturar_ventana.ps1 -Listar
  .\capturar_ventana.ps1 -Listar -Proceso "WINWORD"

.EXAMPLE
  # Solo capturar VS Code
  .\capturar_ventana.ps1 -Titulo "Visual Studio Code" -Salida "$env:TEMP\vscode.png" -Maximizar

.EXAMPLE
  # Capturar una ventana concreta usando el handle que mostro -Listar
  .\capturar_ventana.ps1 -Hwnd 0x2A0F4 -Salida "$env:TEMP\dialogo.png"

.EXAMPLE
  # Ver los botones, menus y campos de una ventana, y hacer clic en uno por su nombre
  .\capturar_ventana.ps1 -Titulo "Bloc de notas" -Elementos
  .\capturar_ventana.ps1 -Titulo "Bloc de notas" -Salida "$env:TEMP\menu.png" -Pasos @("click:Archivo", "wait:500")

.EXAMPLE
  # Clic en un boton (coordenadas medidas sobre una captura previa de esa ventana)
  .\capturar_ventana.ps1 -Titulo "Bloc de notas" -Salida "$env:TEMP\despues.png" -Pasos @("click:120,340", "wait:500")

.NOTES
  Pasos admitidos (en orden):
    wait:<ms>          espera esa cantidad de milisegundos
    keys:<teclas>      teclas en formato SendKeys (^ Ctrl, + Shift, % Alt, {ENTER}, {ESC}...)
    text:<texto>       texto literal; los caracteres especiales de SendKeys se escapan solos
    click:<donde>      clic izquierdo
    dclick:<donde>     doble clic
    rclick:<donde>     clic derecho
    move:<donde>       solo mueve el puntero (menus o ayudas que aparecen al pasar el mouse)
    scroll:x,y,n       rueda del mouse sobre x,y; n > 0 sube, n < 0 baja
    drag:x1,y1,x2,y2   arrastra con el boton izquierdo de x1,y1 a x2,y2
  <donde> es el nombre de un boton, menu o campo (click:Guardar) o un punto x,y.
  El nombre tiene que ser el completo; no importan mayusculas, tildes, "&" ni los
  puntos suspensivos del final. Si no esta, se lo espera hasta 3 segundos.
  Las coordenadas son pixeles dentro de la ventana elegida, medidos sobre una
  captura de esa misma ventana (la esquina superior izquierda es 0,0).

  Seguridad: antes de cada paso se comprueba que la ventana al frente sea del
  mismo programa, y antes de cada clic, que en ese punto no haya otra ventana
  encima (una notificacion, otro programa). En un clic por nombre comprueba ademas
  que sea uno solo, que este habilitado y que otro control no lo tape. Si algo no
  cuadra, se detiene sin hacer nada mas. Al terminar, el puntero vuelve a donde estaba.
#>
param(
    [string]$Titulo = "",
    [string]$Proceso = "",
    [int]$Indice = 1,
    [string]$Hwnd = "",
    [switch]$Listar,
    [switch]$Elementos,
    [string]$Filtro = "",
    [string]$Salida = "",
    [switch]$Maximizar,
    [switch]$PantallaCompleta,
    [string[]]$Pasos = @(),
    [int]$EsperaFinalMs = 600
)

$ErrorActionPreference = "Stop"

# Cuando otro programa lee la salida, que las tildes y la enie de los nombres lleguen bien
if ([Console]::IsOutputRedirected -and [Console]::OutputEncoding.CodePage -ne 65001) {
    try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if (-not ("CapturaVentanaV4" -as [type])) {
    Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class CapturaVentanaV4 {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, int dx, int dy, int data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int v, int size);

    // Ventanas visibles con titulo, de la que esta mas al frente a la de mas atras.
    // Se omiten las "ocultas por DWM" (apps de la Tienda suspendidas, otros escritorios).
    public static List<IntPtr> VentanasVisibles() {
        var lista = new List<IntPtr>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            int oculta;
            bool cloaked = DwmGetWindowAttribute(h, 14, out oculta, 4) == 0 && oculta != 0;
            if (IsWindowVisible(h) && GetWindowTextLength(h) > 0 && !cloaked) lista.Add(h);
            return true;
        }, IntPtr.Zero);
        return lista;
    }
    // Todas las ventanas visibles de un programa, tambien las que no tienen titulo (menus, listas
    // desplegables), de la que esta mas al frente a la de mas atras.
    public static List<IntPtr> VentanasDelPrograma(uint pid) {
        var lista = new List<IntPtr>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            int oculta;
            if (Pid(h) != pid || !IsWindowVisible(h)) return true;
            if (DwmGetWindowAttribute(h, 14, out oculta, 4) == 0 && oculta != 0) return true;
            lista.Add(h);
            return true;
        }, IntPtr.Zero);
        return lista;
    }
    // Sigue la cadena de duenas (un dialogo cuelga de su programa, un menu del dialogo...)
    public static bool CuelgaDe(IntPtr v, IntPtr h) {
        for (int i = 0; i < 20 && v != IntPtr.Zero; i++) {
            if (v == h) return true;
            v = GetWindow(v, 4);   // GW_OWNER
        }
        return false;
    }
    public static string Clase(IntPtr h) {
        var sb = new StringBuilder(256);
        GetClassName(h, sb, sb.Capacity);
        return sb.ToString();
    }
    public static string Titulo(IntPtr h) {
        var sb = new StringBuilder(GetWindowTextLength(h) + 1);
        GetWindowText(h, sb, sb.Capacity);
        return sb.ToString();
    }
    public static uint Pid(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); return pid; }
    // Borde visible de la ventana (sin la sombra); cae a GetWindowRect si DWM no responde
    public static RECT Marco(IntPtr h) {
        RECT r;
        if (DwmGetWindowAttribute(h, 9, out r, 16) != 0) GetWindowRect(h, out r);
        return r;
    }
}
"@
}
$W = [CapturaVentanaV4]

# Coordenadas en pixeles reales aunque Windows tenga escala (125 %, 150 %...)
[void]$W::SetThreadDpiAwarenessContext([IntPtr](-4))
[void]$W::SetProcessDPIAware()

$nombresProceso = @{}
function Nombre-Proceso([uint32]$procId) {
    if (-not $nombresProceso.ContainsKey($procId)) {
        $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
        $nombresProceso[$procId] = if ($p) { $p.ProcessName } else { "?" }
    }
    return $nombresProceso[$procId]
}

function Ventanas-Que-Coinciden {
    foreach ($v in $W::VentanasVisibles()) {
        $t = $W::Titulo($v)
        $procId = $W::Pid($v)
        $nombre = Nombre-Proceso $procId
        if ($Titulo -and $t -notmatch $Titulo) { continue }
        if ($Proceso -and $nombre -notmatch $Proceso) { continue }
        $r = $W::Marco($v)
        [pscustomobject]@{
            Handle = $v; Hex = ('0x{0:X}' -f $v.ToInt64()); ProcId = $procId; Proceso = $nombre; Titulo = $t
            Ancho = $r.Right - $r.Left; Alto = $r.Bottom - $r.Top; Minimizada = $W::IsIconic($v)
        }
    }
}

if ($Listar) {
    $lista = @(Ventanas-Que-Coinciden)
    if ($lista.Count -eq 0) { Write-Output "No hay ventanas visibles que coincidan."; exit 0 }
    Write-Output "N.  Handle     Programa           Tamano     Titulo   (orden: de la mas al frente a la de mas atras)"
    $i = 0
    foreach ($v in $lista) {
        $i++
        $tam = if ($v.Minimizada) { "minimizada" } else { "{0}x{1}" -f $v.Ancho, $v.Alto }
        Write-Output ("{0,-3} {1,-10} {2,-18} {3,-10} {4}" -f $i, $v.Hex, $v.Proceso, $tam, $v.Titulo)
    }
    exit 0
}

function Traer-AlFrente([IntPtr]$v) {
    if ($W::IsIconic($v)) { [void]$W::ShowWindow($v, 9); Start-Sleep -Milliseconds 300 }   # SW_RESTORE
    if ($W::GetForegroundWindow() -eq $v) { return $true }
    # Windows solo deja cambiar el foco al proceso que envio la ultima tecla.
    # Se usa F24 (no hace nada en ninguna app); Alt abriria el menu de la ventana.
    foreach ($tecla in 0x87, 0x12) {
        $W::keybd_event($tecla, 0, 0, [UIntPtr]::Zero)
        [void]$W::SetForegroundWindow($v)
        $W::keybd_event($tecla, 0, 2, [UIntPtr]::Zero)
        Start-Sleep -Milliseconds 400
        if ($W::GetForegroundWindow() -eq $v) { return $true }
    }
    return $false
}

# text: se envia caracter por caracter como Unicode (SendInput con KEYEVENTF_UNICODE).
# Asi no depende de la distribucion del teclado: con SendKeys, en teclados latinoamericanos
# o espanoles el ^ salia como & y el acento grave quedaba como tecla muerta (` + a = a con tilde).
# El salto de linea se envia como la tecla Enter.
if (-not ("TextoUnicodeCV" -as [type])) {
    Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class TextoUnicodeCV {
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNION u; }
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] entradas, int tam);
    static INPUT Tecla(ushort vk, ushort scan, uint flags) {
        var e = new INPUT(); e.type = 1; e.u.ki.wVk = vk; e.u.ki.wScan = scan; e.u.ki.dwFlags = flags; return e;
    }
    // Una letra por vez con una pausa: si se mandan todas juntas, algunas apps (el Bloc de notas
    // de Windows 11, por ejemplo) leen la letra cuando ya llego la siguiente y repiten la ultima.
    public static uint Escribir(string texto, int pausaMs) {
        uint enviados = 0;
        int tam = Marshal.SizeOf(typeof(INPUT));
        foreach (char c in texto) {
            if (c == '\r') continue;
            INPUT[] par = (c == '\n')
                ? new INPUT[] { Tecla(0x0D, 0, 0), Tecla(0x0D, 0, 2) }
                : new INPUT[] { Tecla(0, c, 4), Tecla(0, c, 4 | 2) };   // KEYEVENTF_UNICODE, KEYUP
            enviados += SendInput(2, par, tam);
            System.Threading.Thread.Sleep(pausaMs);
        }
        return enviados;
    }
}
"@
}

function Escapar-SendKeys([string]$texto) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $texto.ToCharArray()) {
        if ('+^%~(){}[]'.Contains([string]$c)) { [void]$sb.Append('{').Append($c).Append('}') }
        else { [void]$sb.Append($c) }
    }
    return $sb.ToString()
}

function Guardar-Captura([int]$x, [int]$y, [int]$ancho, [int]$alto) {
    $bmp = New-Object System.Drawing.Bitmap $ancho, $alto
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $ancho, $alto))
    $carpeta = Split-Path -Parent $Salida
    if ($carpeta -and -not (Test-Path $carpeta)) { New-Item -ItemType Directory -Force $carpeta | Out-Null }
    $bmp.Save($Salida, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Write-Output "Captura guardada: $Salida ($ancho x $alto)"
}

# Pantalla completa sin elegir ventana: todos los monitores juntos
if ($PantallaCompleta -and -not ($Titulo -or $Proceso -or $Hwnd)) {
    if ($Pasos.Count -gt 0) { throw "Para enviar pasos hay que elegir una ventana (-Titulo, -Proceso o -Hwnd)." }
    if (-not $Salida) { throw "Falta -Salida." }
    Guardar-Captura ($W::GetSystemMetrics(76)) ($W::GetSystemMetrics(77)) ($W::GetSystemMetrics(78)) ($W::GetSystemMetrics(79))
    exit 0
}

# Elegir la ventana
$coincidencias = @()
if ($Hwnd) {
    $base = if ($Hwnd -match '^0x') { 16 } else { 10 }
    $h = [IntPtr][Convert]::ToInt64(($Hwnd -replace '^0x', ''), $base)
    if (-not $W::IsWindow($h)) { throw "No existe ninguna ventana con handle $Hwnd. Usa -Listar para ver las que hay." }
} else {
    if (-not ($Titulo -or $Proceso)) { throw "Indica -Titulo, -Proceso o -Hwnd (o usa -Listar para ver las ventanas)." }
    $coincidencias = @(Ventanas-Que-Coinciden)
    if ($coincidencias.Count -eq 0) { throw "No se encontro ninguna ventana visible que coincida. Usa -Listar para ver las que hay." }
    if ($coincidencias.Count -lt $Indice) { throw "Coinciden $($coincidencias.Count) ventana(s); no existe la numero $Indice. Usa -Listar para verlas." }
    $h = $coincidencias[$Indice - 1].Handle
}
$procObjetivo = $W::Pid($h)
Write-Output ("Ventana: '{0}' (programa {1}, PID {2}, handle 0x{3:X})" -f $W::Titulo($h), (Nombre-Proceso $procObjetivo), $procObjetivo, $h.ToInt64())
if ($coincidencias.Count -gt 1) {
    Write-Output "Aviso: coinciden $($coincidencias.Count) ventanas y se uso la numero $Indice. Para elegir una fija, usa -Listar y -Hwnd."
}

# --- Controles por nombre (UI Automation) ------------------------------------------------------
# Windows deja leer el nombre, el tipo y el lugar de los botones, menus y campos de casi cualquier
# programa (es lo que usan los lectores de pantalla). Los juegos, Tkinter y otros programas que
# dibujan todo por su cuenta no dan nada: ahi hay que ir por coordenadas.
# Se usa la version nativa (COM) y no la de .NET, que ve los controles clasicos como paneles sin tipo.
if (-not ("ControlesCV" -as [type])) {
    Add-Type @"
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

// Solo se declaran los metodos hasta el ultimo que se usa, y EN ORDEN: COM los llama por posicion.
[ComImport, Guid("352ffba8-0973-437c-a61f-f64cafd81df9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ICondicionCV { }
[ComImport, Guid("b32a92b5-bc25-4078-9c08-d7ee95c48e03"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IPedidoCV { void AddProperty(int id); }
[ComImport, Guid("14314595-b4bc-4055-95f2-58f2e42c9855"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IListaCV { int Length(); IElementoCV GetElement(int i); }
[ComImport, Guid("4042c624-389c-4afc-a630-9df854a541fc"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ICaminaCV { IElementoCV GetParentElement(IElementoCV e); }
[ComImport, Guid("d22108aa-8ac5-49a5-837b-37bbb3d7591e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IElementoCV {
    void SetFocus();
    [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_I4)] int[] GetRuntimeId();
    IElementoCV FindFirst(int alcance, ICondicionCV c);
    IListaCV FindAll(int alcance, ICondicionCV c);
    IElementoCV FindFirstBuildCache(int alcance, ICondicionCV c, IPedidoCV p);
    IListaCV FindAllBuildCache(int alcance, ICondicionCV c, IPedidoCV p);
    IElementoCV BuildUpdatedCache(IPedidoCV p);
    [return: MarshalAs(UnmanagedType.Struct)] object GetCurrentPropertyValue(int id);
    [return: MarshalAs(UnmanagedType.Struct)] object GetCurrentPropertyValueEx(int id, int sinDefecto);
    [return: MarshalAs(UnmanagedType.Struct)] object GetCachedPropertyValue(int id);
}
[StructLayout(LayoutKind.Sequential)] public struct PuntoCV { public int X, Y; }
[ComImport, Guid("30cbe57d-d9d0-452a-ab13-7ac5ac4825ee"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IAutomatizaCV {
    int CompareElements(IElementoCV a, IElementoCV b);
    int CompareRuntimeIds([MarshalAs(UnmanagedType.SafeArray)] int[] a, [MarshalAs(UnmanagedType.SafeArray)] int[] b);
    IElementoCV GetRootElement();
    IElementoCV ElementFromHandle(IntPtr h);
    IElementoCV ElementFromPoint(PuntoCV p);
    IElementoCV GetFocusedElement();
    IElementoCV GetRootElementBuildCache(IPedidoCV p);
    IElementoCV ElementFromHandleBuildCache(IntPtr h, IPedidoCV p);
    IElementoCV ElementFromPointBuildCache(PuntoCV pt, IPedidoCV p);
    IElementoCV GetFocusedElementBuildCache(IPedidoCV p);
    ICaminaCV CreateTreeWalker(ICondicionCV c);
    ICaminaCV ControlViewWalker();
    ICaminaCV ContentViewWalker();
    ICaminaCV RawViewWalker();
    ICondicionCV RawViewCondition();
    ICondicionCV ControlViewCondition();
    ICondicionCV ContentViewCondition();
    IPedidoCV CreateCacheRequest();
}

public class ControlCV {
    public IElementoCV Elemento; public IntPtr Ventana;
    public string Tipo, Nombre, Clave;
    public bool Habilitado, EnBarra;
    public double Izq, Arr, Ancho, Alto;
    public int X { get { return (int)Math.Floor(Izq + Ancho / 2); } }
    public int Y { get { return (int)Math.Floor(Arr + Alto / 2); } }
    public bool Contiene(ControlCV o) {
        return o.Izq >= Izq && o.Arr >= Arr && o.Izq + o.Ancho <= Izq + Ancho && o.Arr + o.Alto <= Arr + Alto && (o.Ancho < Ancho || o.Alto < Alto);
    }
}

public static class ControlesCV {
    static readonly string[] Tipos = { "boton", "calendario", "casilla", "desplegable", "campo", "enlace", "imagen", "de lista", "lista", "menu", "barra de menu",
        "menu", "progreso", "opcion", "barra", "deslizador", "numero", "barra de estado", "pestanas", "pestana", "texto", "herramientas", "ayuda", "arbol", "de arbol",
        "otro", "grupo", "tirador", "tabla", "fila", "documento", "boton", "ventana", "panel", "encabezados", "encabezado", "tabla", "barra de titulo", "separador" };
    // Los tipos que se usan con un clic (los demas son textos, dibujos y cajas)
    static readonly HashSet<int> DeAccion = new HashSet<int> { 0, 2, 3, 4, 5, 7, 11, 13, 15, 16, 19, 24, 29, 30, 31, 35 };
    static readonly HashSet<string> NombresAccion = new HashSet<string>();
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref PuntoCV p);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint cual);
    static readonly IAutomatizaCV Uia;
    static readonly IPedidoCV Pedido;
    static ControlesCV() {
        foreach (int i in DeAccion) NombresAccion.Add(Tipos[i]);
        Uia = (IAutomatizaCV)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("ff48dba4-60ef-4201-aa87-54103eef594e")));
        // Todos los datos se piden juntos: uno por uno, cada boton serian varias idas y vueltas al otro programa
        Pedido = Uia.CreateCacheRequest();
        foreach (int id in new int[] { 30001, 30003, 30005, 30010, 30020, 30022 }) Pedido.AddProperty(id);
    }
    public static bool EsDeAccion(string tipo) { return NombresAccion.Contains(tipo); }

    // "Guardar &como...<tab>Ctrl+G" y "guardar como" tienen que ser lo mismo
    public static string Normalizar(string s) {
        if (string.IsNullOrEmpty(s)) return "";
        s = s.Split('\t')[0].Replace("&", "").Replace("\u2026", "...").Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder();
        foreach (char c in s) if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) sb.Append(c);
        s = Regex.Replace(sb.ToString(), @"\s+", " ").Trim();
        if (s.EndsWith("...")) s = s.Substring(0, s.Length - 3).Trim();
        return s.ToLowerInvariant();
    }

    // Los controles visibles de una ventana. No le cambia el foco ni la toca.
    public static List<ControlCV> De(IntPtr ventana) {
        var lista = new List<ControlCV>();
        IListaCV todos;
        int n;
        try {
            todos = Uia.ElementFromHandle(ventana).FindAllBuildCache(4, Uia.ControlViewCondition(), Pedido);   // 4 = todos los de adentro
            n = todos.Length();
        } catch (Exception) { return lista; }   // la ventana se cerro mientras se leia
        // Lo que queda por encima del area propia de la ventana es la barra de titulo
        var esquina = new PuntoCV(); ClientToScreen(ventana, ref esquina);
        var ajenas = new List<ControlCV>();
        for (int i = 0; i < n; i++) {
            try {
                IElementoCV e = todos.GetElement(i);
                double[] r = e.GetCachedPropertyValue(30001) as double[];
                if (r == null || !(r[2] >= 1) || !(r[3] >= 1) || double.IsInfinity(r[0])) continue;
                int tipo = Convert.ToInt32(e.GetCachedPropertyValue(30003)) - 50000;
                var c = new ControlCV {
                    Elemento = e, Ventana = ventana, Nombre = (e.GetCachedPropertyValue(30005) as string) ?? "",
                    Tipo = tipo >= 0 && tipo < Tipos.Length ? Tipos[tipo] : "otro",
                    Habilitado = !false.Equals(e.GetCachedPropertyValue(30010)), Izq = r[0], Arr = r[1], Ancho = r[2], Alto = r[3]
                };
                // Un dialogo figura tambien adentro de su duena: se lee aparte, asi que aca se saltea entero
                IntPtr suya = new IntPtr(Convert.ToInt32(e.GetCachedPropertyValue(30020)));
                if (suya != IntPtr.Zero && suya != ventana && GetAncestor(suya, 2) == suya) { ajenas.Add(c); continue; }
                if (ajenas.Exists(delegate (ControlCV a) { return a.Contiene(c); })) continue;
                if (true.Equals(e.GetCachedPropertyValue(30022))) continue;   // fuera de la vista (mas abajo en una lista, por ejemplo)
                c.Clave = Normalizar(c.Nombre);
                c.EnBarra = c.Y < esquina.Y;
                lista.Add(c);
            } catch (Exception) { }   // un control que desaparecio en el medio
        }
        return lista;
    }

    // Que en el centro del control se lo vea a el (o a algo de adentro) y no a otro que lo tapa.
    // Devuelve null si esta bien, o el nombre del que lo tapa.
    public static string TapadoPor(ControlCV c) {
        IElementoCV enPunto;
        try { enPunto = Uia.ElementFromPoint(new PuntoCV { X = c.X, Y = c.Y }); } catch (Exception) { return null; }
        if (enPunto == null || Alcanza(enPunto, c.Elemento) || Alcanza(c.Elemento, enPunto)) return null;
        try { return (enPunto.GetCurrentPropertyValue(30005) as string) ?? ""; } catch (Exception) { return ""; }
    }
    // Subiendo desde a, se llega a b?
    static bool Alcanza(IElementoCV a, IElementoCV b) {
        ICaminaCV camina = Uia.RawViewWalker();
        for (int i = 0; i < 40 && a != null; i++) {
            try { if (Uia.CompareElements(a, b) != 0) return true; a = camina.GetParentElement(a); } catch (Exception) { return false; }
        }
        return false;
    }
}
"@
}

# Donde buscar: lo que esta mas a mano primero. Un menu abierto, el dialogo del frente, la ventana
# elegida y, al final, las demas ventanas que cuelgan de ella.
function Ventanas-DondeBuscar {
    $frente = $W::GetForegroundWindow()
    $menus = @(); $otras = @(); $delante = $true
    foreach ($v in $W::VentanasDelPrograma($procObjetivo)) {
        if ($v -eq $h) { $delante = $false; continue }
        $sinTitulo = $W::GetWindowTextLength($v) -eq 0
        # La barra de tareas y el escritorio son del mismo programa que el Explorador: nunca se buscan ahi
        if ($W::Clase($v) -match '^(Shell_TrayWnd|Shell_SecondaryTrayWnd|Progman|WorkerW)$') { continue }
        if ($W::CuelgaDe($v, $h)) { if ($sinTitulo) { $menus += $v } else { $otras += $v } }
        elseif ($sinTitulo -and $delante) { $menus += $v }
    }
    $menus
    if ($otras -contains $frente) { $frente }
    $h
    $otras | Where-Object { $_ -ne $frente }
}

# De todos los que se llaman igual, los que de verdad compiten. Vacio = no esta; mas de uno = hay que elegir.
function Elegir-PorNombre([string]$clave, $controles) {
    $c = @($controles | Where-Object { $_.Clave -ceq $clave })
    # Un boton le gana al texto que tiene adentro o a la etiqueta de al lado
    if ($c.Count -gt 1) { $a = @($c | Where-Object { [ControlesCV]::EsDeAccion($_.Tipo) }); if ($a.Count -gt 0) { $c = $a } }
    if ($c.Count -gt 1) { $a = @($c | Where-Object { -not $_.EnBarra }); if ($a.Count -gt 0) { $c = $a } }
    # Uno adentro de otro de distinto tipo (una fila con su enlace) es el mismo: queda el de afuera
    if ($c.Count -gt 1) {
        $c = @(foreach ($x in $c) {
            $adentro = $c | Where-Object { $_.Tipo -ne $x.Tipo -and $_.Contiene($x) }
            if (-not $adentro) { $x }
        })
    }
    return , $c
}

function Relativo($c) { $m = $W::Marco($h); return "{0},{1}" -f ($c.X - $m.Left), ($c.Y - $m.Top) }

if ($Elementos) {
    if ($Pasos.Count -gt 0) { throw "-Elementos solo muestra los controles: usalo sin -Pasos." }
    if ($W::IsIconic($h)) { throw "La ventana esta minimizada: no se pueden leer sus controles. Traela al frente primero (por ejemplo, con una captura)." }
    $ya = @{}   # un menu abierto puede figurar en su ventana y en la del menu: se muestra una vez
    $todos = @(foreach ($v in Ventanas-DondeBuscar) { [ControlesCV]::De($v) }) | Where-Object {
        $llave = "$($_.Tipo)|$($_.Clave)|$($_.X)|$($_.Y)"
        -not $_.EnBarra -and -not $ya.ContainsKey($llave) -and ($ya[$llave] = $true)
    }
    $filas = @($todos | Where-Object {
        if ($Filtro) { $_.Nombre -match $Filtro -or $_.Clave -match $Filtro }
        else { [ControlesCV]::EsDeAccion($_.Tipo) -and ($_.Clave -or $_.Tipo -in 'campo', 'desplegable', 'documento') }
    })
    if ($filas.Count -eq 0) {
        if ($Filtro) { Write-Output "Ningun control visible coincide con '$Filtro'." }
        else { Write-Output "Esta ventana no muestra los nombres de sus controles (pasa en juegos, en Tkinter y en programas que dibujan todo por su cuenta). Usa una captura y coordenadas." }
        exit 0
    }
    Write-Output "Tipo         Centro      Nombre   (el centro sirve como x,y en los pasos)"
    foreach ($f in $filas | Select-Object -First 100) {
        $nombre = if ($f.Clave) { $f.Nombre -replace '\s+', ' ' } else { '(sin nombre)' }
        if ($nombre.Length -gt 90) { $nombre = $nombre.Substring(0, 87) + '...' }
        if (-not $f.Habilitado) { $nombre += '   (deshabilitado)' }
        if ($f.Ventana -ne $h) { $nombre += "   (en otra ventana: '$($W::Titulo($f.Ventana))')" }
        Write-Output ("{0,-12} {1,-11} {2}" -f $f.Tipo, (Relativo $f), $nombre)
    }
    if ($filas.Count -gt 100) { Write-Output "... y $($filas.Count - 100) mas. Acota con -Filtro `"parte del nombre`"." }
    exit 0
}

if (-not (Traer-AlFrente $h)) { throw "Windows no dejo traer la ventana al frente. Pide al usuario que haga click en ella y repite." }
if ($Maximizar) { [void]$W::ShowWindow($h, 3); Start-Sleep -Milliseconds 700 }   # SW_MAXIMIZE

# La ventana elegida y lo que cuelga de ella (sus dialogos, menus y ventanas emergentes).
# No alcanza con que sea del mismo programa: Word, VS Code o el Explorador tienen varias
# ventanas principales en un mismo proceso, y el texto podia terminar en otro documento.
function Es-DeLaVentana([IntPtr]$v) {
    if ($v -eq [IntPtr]::Zero -or $W::Pid($v) -ne $procObjetivo) { return $false }
    if ($W::CuelgaDe($v, $h)) { return $true }   # la elegida misma, o algo que se abrio desde ella
    $duena = $W::GetAncestor($v, 3)   # GA_ROOTOWNER: la ventana principal de la que depende
    if ($duena -eq [IntPtr]::Zero) { $duena = $v }
    if ($duena -eq $h) { return $true }
    # Sin titulo: un menu o una ventana emergente suelta. Con titulo: otra ventana principal (otro documento).
    return ($W::GetWindowTextLength($duena) -eq 0)
}

function Exigir-AlFrente([string]$paso) {
    if (-not (Es-DeLaVentana ($W::GetForegroundWindow()))) {
        throw "La ventana elegida dejo de estar al frente antes del paso '$paso'. Se detuvo para no actuar sobre otra ventana."
    }
}

function Numeros([string]$valor, [int]$cantidad, [string]$paso) {
    $n = @($valor -split ',' | ForEach-Object {
        $t = $_.Trim()
        if ($t -notmatch '^-?\d+$') { throw "El paso '$paso' necesita $cantidad numeros enteros separados por coma." }
        [int]$t
    })
    if ($n.Count -ne $cantidad) { throw "El paso '$paso' necesita $cantidad numeros separados por coma." }
    return , $n
}

# Convierte x,y de la ventana a coordenadas de pantalla y comprueba que el clic caiga en ella
function A-Pantalla([int]$x, [int]$y, [string]$paso) {
    $r = $W::Marco($h)
    $ancho = $r.Right - $r.Left; $alto = $r.Bottom - $r.Top
    if ($x -lt 0 -or $y -lt 0 -or $x -ge $ancho -or $y -ge $alto) {
        throw "El punto $x,$y del paso '$paso' queda fuera de la ventana ($ancho x $alto)."
    }
    $p = New-Object CapturaVentanaV4+POINT
    $p.X = $r.Left + $x; $p.Y = $r.Top + $y
    $raiz = $W::GetAncestor($W::WindowFromPoint($p), 2)   # GA_ROOT
    if (-not ($raiz -eq $h -or (Es-DeLaVentana $raiz))) {
        throw "En el punto $x,$y del paso '$paso' hay otra ventana encima ('$($W::Titulo($raiz))'). Se detuvo sin hacer clic."
    }
    return $p
}

# Busca un control por su nombre. Si no esta (o esta deshabilitado) lo espera hasta 3 segundos.
function Buscar-PorNombre([string]$nombre, [string]$paso) {
    $clave = [ControlesCV]::Normalizar($nombre)
    if (-not $clave) { throw "Al paso '$paso' le falta el nombre del control o las coordenadas x,y." }
    $limite = (Get-Date).AddSeconds(3)
    while ($true) {
        $vistos = @(); $c = @()
        foreach ($v in Ventanas-DondeBuscar) {
            $deEsta = @([ControlesCV]::De($v))
            $vistos += $deEsta
            $c = Elegir-PorNombre $clave $deEsta
            if ($c.Count -gt 0) { break }
        }
        if ($c.Count -eq 1 -and $c[0].Habilitado) { return $c[0] }
        if ($c.Count -gt 1) {
            throw "Hay $($c.Count) controles que se llaman '$nombre' (paso '$paso'): $((($c | Select-Object -First 8 | ForEach-Object { Relativo $_ }) -join ' ; ')). Usa las coordenadas del que quieras. No se hizo clic."
        }
        if ((Get-Date) -ge $limite) { break }
        Start-Sleep -Milliseconds 250
    }
    if ($c.Count -eq 1) { throw "'$nombre' esta deshabilitado (paso '$paso'). No se hizo clic." }
    $conNombre = @($vistos | Where-Object { $_.Clave -and -not $_.EnBarra })
    if ($conNombre.Count -eq 0) {
        throw "Esta ventana no muestra los nombres de sus controles (paso '$paso'). Usa una captura y coordenadas. No se hizo clic."
    }
    $parecidos = @($conNombre | Where-Object { $_.Clave.Contains($clave) -or ($_.Clave.Length -ge 3 -and $clave.Contains($_.Clave)) } |
        ForEach-Object { "'" + ($_.Nombre -replace '\s+', ' ') + "'" } | Select-Object -Unique -First 6)
    $pista = if ($parecidos.Count -gt 0) { "Parecidos: $($parecidos -join ', ')." } else { "Usa -Elementos para ver los nombres que hay." }
    throw "No hay ningun control visible que se llame '$nombre' (paso '$paso'). $pista No se hizo clic."
}

# <donde> es "x,y" o el nombre de un control
function Punto-DelPaso([string]$valor, [string]$paso) {
    if ($valor -match '^[\s\d,-]*,[\s\d,-]*$') {
        $n = Numeros $valor 2 $paso
        return A-Pantalla $n[0] $n[1] $paso
    }
    $c = Buscar-PorNombre $valor $paso
    Exigir-AlFrente $paso   # buscar puede llevar unos segundos: se vuelve a mirar
    $p = New-Object CapturaVentanaV4+POINT
    $p.X = $c.X; $p.Y = $c.Y
    $raiz = $W::GetAncestor($W::WindowFromPoint($p), 2)
    if (-not ($raiz -eq $h -or (Es-DeLaVentana $raiz))) {
        throw "'$valor' esta tapado por otra ventana ('$($W::Titulo($raiz))') (paso '$paso'). Se detuvo sin hacer clic."
    }
    $tapa = [ControlesCV]::TapadoPor($c)
    if ($null -ne $tapa) {
        throw "En el centro de '$valor' hay otro control ('$tapa') (paso '$paso'). Se detuvo sin hacer clic: mira una captura y usa coordenadas."
    }
    $script:aviso = "$($c.Tipo) '$($c.Nombre -replace '\s+', ' ')' en $(Relativo $c)"
    if (-not [ControlesCV]::EsDeAccion($c.Tipo)) { $script:aviso += " (ojo: no es un boton ni un campo; mira si paso algo)" }
    return $p
}

# Mueve el puntero como un mouse de verdad (movimiento absoluto sobre todos los monitores).
# Solo con SetCursorPos, los lienzos modernos (Paint de Windows 11) no ven el movimiento y
# un arrastre queda en un punto.
function Mover-Real([int]$x, [int]$y) {
    $vx = $W::GetSystemMetrics(76); $vy = $W::GetSystemMetrics(77); $vw = $W::GetSystemMetrics(78); $vh = $W::GetSystemMetrics(79)
    $nx = [int][Math]::Round(($x - $vx) * 65535.0 / ($vw - 1))
    $ny = [int][Math]::Round(($y - $vy) * 65535.0 / ($vh - 1))
    $W::mouse_event(0xC001, $nx, $ny, 0, [UIntPtr]::Zero)   # MOVE | VIRTUALDESK | ABSOLUTE
}

function Mover-Puntero($p) { Mover-Real $p.X $p.Y; [void]$W::SetCursorPos($p.X, $p.Y); Start-Sleep -Milliseconds 80 }

function Pulsar([uint32]$abajo, [uint32]$arriba) {
    $W::mouse_event($abajo, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 40
    $W::mouse_event($arriba, 0, 0, 0, [UIntPtr]::Zero)
}

$usaMouse = @($Pasos | Where-Object { $_ -match '^(click|dclick|rclick|move|scroll|drag):' }).Count -gt 0
$cursorOriginal = New-Object CapturaVentanaV4+POINT
[void]$W::GetCursorPos([ref]$cursorOriginal)

try {
    foreach ($paso in $Pasos) {
        $tipo, $valor = $paso -split ':', 2
        if ($tipo -ne 'wait') { Exigir-AlFrente $paso }
        switch ($tipo) {
            'wait' { Start-Sleep -Milliseconds ([int]$valor) }
            'keys' { [System.Windows.Forms.SendKeys]::SendWait($valor) }
            'text' {
                $enviados = [TextoUnicodeCV]::Escribir($valor, 8)
                if ($valor.Length -gt 0 -and $enviados -eq 0) { throw "Windows no acepto el texto del paso '$paso' (puede estar abierto como administrador)." }
            }
            'click' {
                Mover-Puntero (Punto-DelPaso $valor $paso); Pulsar 0x02 0x04
            }
            'dclick' {
                Mover-Puntero (Punto-DelPaso $valor $paso); Pulsar 0x02 0x04; Start-Sleep -Milliseconds 60; Pulsar 0x02 0x04
            }
            'rclick' {
                Mover-Puntero (Punto-DelPaso $valor $paso); Pulsar 0x08 0x10
            }
            'move' {
                Mover-Puntero (Punto-DelPaso $valor $paso)
            }
            'scroll' {
                $n = Numeros $valor 3 $paso
                Mover-Puntero (A-Pantalla $n[0] $n[1] $paso)
                $W::mouse_event(0x0800, 0, 0, 120 * $n[2], [UIntPtr]::Zero)   # MOUSEEVENTF_WHEEL
            }
            'drag' {
                $n = Numeros $valor 4 $paso
                $desde = A-Pantalla $n[0] $n[1] $paso
                $hasta = A-Pantalla $n[2] $n[3] $paso
                Mover-Puntero $desde
                $W::mouse_event(0x02, 0, 0, 0, [UIntPtr]::Zero)
                for ($i = 1; $i -le 15; $i++) {
                    Mover-Real ($desde.X + [int](($hasta.X - $desde.X) * $i / 15)) ($desde.Y + [int](($hasta.Y - $desde.Y) * $i / 15))
                    Start-Sleep -Milliseconds 20
                }
                Mover-Puntero $hasta
                $W::mouse_event(0x04, 0, 0, 0, [UIntPtr]::Zero)
            }
            default { throw "Paso no reconocido: '$paso' (usa wait, keys, text, click, dclick, rclick, move, scroll o drag)." }
        }
        if ($script:aviso) { Write-Output "${tipo}: $script:aviso"; $script:aviso = "" }
        if ($tipo -ne 'wait') { Start-Sleep -Milliseconds 120 }
    }

    if (-not $Salida) { Write-Output "Sin -Salida: no se guardo captura."; return }

    Start-Sleep -Milliseconds $EsperaFinalMs
    if ($PantallaCompleta) {
        Guardar-Captura ($W::GetSystemMetrics(76)) ($W::GetSystemMetrics(77)) ($W::GetSystemMetrics(78)) ($W::GetSystemMetrics(79))
    } else {
        if (-not $W::IsWindow($h)) { throw "La ventana se cerro durante los pasos; no hay nada que capturar." }
        if (-not (Es-DeLaVentana ($W::GetForegroundWindow()))) { [void](Traer-AlFrente $h) }
        $r = $W::Marco($h)
        Guardar-Captura $r.Left $r.Top ($r.Right - $r.Left) ($r.Bottom - $r.Top)
    }
} finally {
    if ($usaMouse) { [void]$W::SetCursorPos($cursorOriginal.X, $cursorOriginal.Y) }
}
