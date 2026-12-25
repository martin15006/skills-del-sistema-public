# Ventana de prueba (WPF) para el clic por nombre de la skill captura-ventana.
# Tiene a proposito los casos dificiles: un nombre dentro de otro ("Guardar" y "No guardar"),
# dos botones iguales, uno deshabilitado, uno tapado por otro, uno que aparece tarde, nombres con
# tilde, un menu (que se abre en su propia ventana) y un campo con etiqueta.
# Registra cada clic en -Registro. -Pantalla elige el monitor (1 = principal).
param(
    [Parameter(Mandatory = $true)][string]$Registro,
    [Parameter(Mandatory = $true)][string]$Listo,
    [int]$Pantalla = 1
)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

function L([string]$m) { Add-Content -Path $Registro -Value $m -Encoding UTF8 }
Set-Content -Path $Registro -Value "inicio" -Encoding UTF8

# Los caracteres del espanol van como codigos (&#xF1; es la enie): asi el archivo sigue en ASCII
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Prueba captura-ventana - Nombres" Width="640" Height="420" WindowStartupLocation="Manual">
  <DockPanel>
    <Menu DockPanel.Dock="Top">
      <MenuItem Header="_Archivo" x:Name="mArchivo">
        <MenuItem Header="_Guardar" x:Name="mGuardar" InputGestureText="Ctrl+G"/>
        <MenuItem Header="Guardar _como&#x2026;" x:Name="mComo"/>
      </MenuItem>
    </Menu>
    <Canvas>
      <Label Content="_Nombre" x:Name="eNombre" Target="{Binding ElementName=tNombre}" Canvas.Left="20" Canvas.Top="14"/>
      <TextBox x:Name="tNombre" AutomationProperties.LabeledBy="{Binding ElementName=eNombre}" Width="220" Height="26" Canvas.Left="90" Canvas.Top="14"/>
      <Button x:Name="bGuardar" Content="Guardar" Width="120" Height="34" Canvas.Left="20" Canvas.Top="60"/>
      <Button x:Name="bNo" Content="No guardar" Width="120" Height="34" Canvas.Left="150" Canvas.Top="60"/>
      <Button x:Name="bBorrar" Content="Borrar" IsEnabled="False" Width="120" Height="34" Canvas.Left="280" Canvas.Top="60"/>
      <Button x:Name="bEd1" Content="Editar" Width="120" Height="34" Canvas.Left="20" Canvas.Top="110"/>
      <Button x:Name="bEd2" Content="Editar" Width="120" Height="34" Canvas.Left="150" Canvas.Top="110"/>
      <Button x:Name="bAnadir" Content="A&#xF1;adir p&#xE1;gina" Width="120" Height="34" Canvas.Left="280" Canvas.Top="110"/>
      <Button x:Name="bTarde" Content="Mostrar otro" Width="120" Height="34" Canvas.Left="20" Canvas.Top="160"/>
      <Button x:Name="bNuevo" Content="Aparecido" Visibility="Hidden" Width="120" Height="34" Canvas.Left="150" Canvas.Top="160"/>
      <Button x:Name="bTapado" Content="Tapado" Width="120" Height="34" Canvas.Left="280" Canvas.Top="160"/>
      <Button x:Name="bEncima" Content="Encima" Width="140" Height="44" Canvas.Left="270" Canvas.Top="155"/>
      <CheckBox x:Name="cAcepto" Content="Acepto" Canvas.Left="20" Canvas.Top="215"/>
      <Button x:Name="bCerrar" Content="Cerrar" Width="120" Height="34" Canvas.Left="150" Canvas.Top="205"/>
    </Canvas>
  </DockPanel>
</Window>
'@
$v = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$orden = @([System.Windows.Forms.Screen]::AllScreens | Sort-Object { -not $_.Primary })   # la principal primero
if ($orden.Count -lt $Pantalla) { throw "Windows informa $($orden.Count) pantalla(s): no existe la numero $Pantalla. No se abrio nada." }
$zona = $orden[$Pantalla - 1].WorkingArea
L "pantalla $Pantalla de $($orden.Count): $zona"
# Nace fuera de la vista y despues se la lleva a su pantalla: FancyZones (PowerToys) tiene una opcion que
# manda toda ventana NUEVA a la pantalla activa, y asi no la alcanza.
Add-Type -Namespace PruebaCaptura -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr z, int x, int y, int w, int t, uint f);'
$v.Left = -20000; $v.Top = -20000

foreach ($n in 'bGuardar', 'bNo', 'bBorrar', 'bEd1', 'bEd2', 'bAnadir', 'bTapado', 'bEncima', 'mGuardar', 'mComo') {
    $v.FindName($n).Add_Click({ L "clic $($this.Name)"; $args[1].Handled = $true })
}
$v.FindName('bEd1').Add_MouseDoubleClick({ L "doble bEd1" })
$v.FindName('bNo').Add_MouseRightButtonUp({ L "derecho bNo" })
$v.FindName('cAcepto').Add_Click({ L "acepto=$($this.IsChecked)" })
$v.FindName('tNombre').Add_TextChanged({ L "nombre=$($this.Text)" })
$v.FindName('bCerrar').Add_Click({ L "clic bCerrar"; $v.Close() })
$v.FindName('bTarde').Add_Click({
    L "clic bTarde"
    $script:reloj = New-Object Windows.Threading.DispatcherTimer
    $script:reloj.Interval = [TimeSpan]::FromMilliseconds(1200)
    $script:reloj.Add_Tick({ $script:reloj.Stop(); $v.FindName('bNuevo').Visibility = 'Visible' })
    $script:reloj.Start()
})
$v.FindName('bNuevo').Add_Click({ L "clic bNuevo" })
$v.Add_ContentRendered({
    $script:mudanza = New-Object Windows.Threading.DispatcherTimer
    $script:mudanza.Interval = [TimeSpan]::FromMilliseconds(500)
    $script:mudanza.Add_Tick({
        $script:mudanza.Stop()
        $h = (New-Object Windows.Interop.WindowInteropHelper $v).Handle
        [void][PruebaCaptura.Win]::SetWindowPos($h, [IntPtr]::Zero, $zona.X + 80, $zona.Y + 60, 0, 0, 0x15)   # sin cambiar tamano, orden ni foco
        Set-Content -Path $Listo -Value ('0x{0:X}' -f $h.ToInt64()) -Encoding ASCII
    })
    $script:mudanza.Start()
})
$v.Add_Closed({ L "cerrada" })
[void]$v.ShowDialog()
