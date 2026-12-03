# ============================================================
#  XAML - generadores de tarjetas
# ============================================================
function New-Card([string]$name, [string]$icon, [string]$title, [string]$desc, [string]$ctlName, [string]$ctlStyle, [string]$badgeText = 'APLICADO', [switch]$Logo) {
    # Con -Logo el circulo lleva una imagen (el logo del programa) y el icono de categoria
    # oculto debajo, que se muestra si el logo no se puede cargar
    $bubble = if ($Logo) {
        "<Border Style=`"{StaticResource Bubble}`"><Grid><TextBlock x:Name=`"glyph_$name`" Text=`"&#x$icon;`" Style=`"{StaticResource Icon}`" Visibility=`"Collapsed`"/>" +
        "<Image x:Name=`"img_$name`" Width=`"26`" Height=`"26`" RenderOptions.BitmapScalingMode=`"HighQuality`"/></Grid></Border>"
    } else {
        "<Border Style=`"{StaticResource Bubble}`"><TextBlock Text=`"&#x$icon;`" Style=`"{StaticResource Icon}`"/></Border>"
    }
@"
<Border x:Name="card_$name" Style="{StaticResource Card}" Tag="$name">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    $bubble
    <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
      <StackPanel Orientation="Horizontal">
        <TextBlock Text="$title" Style="{StaticResource CardTitle}"/>
        <Border x:Name="badge_$name" Visibility="Collapsed" Background="#12352A" CornerRadius="5" Padding="7,1" Margin="10,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="$badgeText" Foreground="#34D399" FontSize="10" FontWeight="Bold"/>
        </Border>
        <Border x:Name="badge2_$name" Visibility="Collapsed" Background="#3A2A0E" CornerRadius="5" Padding="7,1" Margin="6,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="ACTUALIZAR" Foreground="#F59E0B" FontSize="10" FontWeight="Bold"/>
        </Border>
      </StackPanel>
      <TextBlock Text="$desc" Style="{StaticResource CardDesc}"/>
    </StackPanel>
    <CheckBox x:Name="$ctlName" Tag="$name" Grid.Column="2" Style="{StaticResource $ctlStyle}" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@
}
$essCards  = ($Tweaks | Where-Object Sec -eq 'Esenciales' | ForEach-Object { New-Card "t_$($_.Id)" $_.Icon $_.Title $_.Desc "chk_$($_.Id)" 'Round' }) -join ''
$advCards  = ($Tweaks | Where-Object Sec -eq 'Avanzados'  | ForEach-Object { New-Card "t_$($_.Id)" $_.Icon $_.Title $_.Desc "chk_$($_.Id)" 'Round' }) -join ''
$prefCards = ($Prefs | Where-Object Sec -ne 'Programacion' | ForEach-Object { New-Card "p_$($_.Id)" $_.Icon $_.Title $_.Desc "pref_$($_.Id)" 'Switch' }) -join ''
$devCards  = ($Prefs | Where-Object Sec -eq 'Programacion' | ForEach-Object { New-Card "p_$($_.Id)" $_.Icon $_.Title $_.Desc "pref_$($_.Id)" 'Switch' }) -join ''
$appIdx = 0
$appSections = ($Apps | Group-Object Cat | ForEach-Object {
    $cards = ($_.Group | ForEach-Object {
        $_ | Add-Member -NotePropertyName Key -NotePropertyValue "a_$appIdx" -Force
        New-Card "a_$appIdx" $CatIcon[$_.Cat] $_.Name $_.Id "app_$appIdx" 'Round' 'INSTALADO' -Logo
        $appIdx++
    }) -join ''
    $cat = $_.Name -replace 'Programacion', 'Programaci&#243;n' -replace 'Comunicacion', 'Comunicaci&#243;n'
    "<TextBlock Text=`"$cat`" Style=`"{StaticResource Section}`"/><UniformGrid Columns=`"3`">$cards</UniformGrid>"
}) -join ''
$profileCards = ($Profiles | ForEach-Object {
@"
<Button x:Name="prof_$($_.Id)" Tag="$($_.Id)" Style="{StaticResource ProfileBtn}">
  <StackPanel>
    <Border Style="{StaticResource Bubble}" HorizontalAlignment="Left" Width="44" Height="44" CornerRadius="12"><TextBlock Text="&#x$($_.Icon);" Style="{StaticResource Icon}" FontSize="20"/></Border>
    <TextBlock Text="$($_.Title)" FontSize="17" FontWeight="SemiBold" Foreground="#F4F1FA" Margin="0,14,0,4"/>
    <TextBlock Text="$($_.Desc)" Style="{StaticResource CardDesc}"/>
    <TextBlock Text="$($_.Ids.Count) ajustes  &#x2192;" Foreground="#C084FC" FontSize="12" Margin="0,12,0,0"/>
  </StackPanel>
</Button>
"@ }) -join ''
$hwKeys = [ordered]@{ Cpu=@($I.Cpu,'Procesador'); Ram=@($I.Ram,'Memoria RAM'); Gpu=@($I.Monitor,'Tarjeta gr&#225;fica'); Hz=@($I.Monitor,'Monitor')
                      Bar=@($I.Bolt,'Resizable BAR'); Disk=@($I.Disk,'Disco del sistema'); Disks=@($I.Disk,'Otros discos'); Power=@($I.Power,'Plan de energ&#237;a')
                      Restore=@($I.Restore,'Restauraci&#243;n'); Startup=@($I.Apps,'Arranque'); Os=@($I.Window,'Windows') }
$hwCards = ($hwKeys.Keys | ForEach-Object {
@"
<Border Style="{StaticResource Card}">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Border Style="{StaticResource Bubble}" VerticalAlignment="Top"><TextBlock Text="&#x$($hwKeys[$_][0]);" Style="{StaticResource Icon}"/></Border>
    <StackPanel Grid.Column="1" Margin="14,0,0,0">
      <StackPanel Orientation="Horizontal">
        <Ellipse x:Name="hwdot_$_" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0" VerticalAlignment="Center"/>
        <TextBlock Text="$($hwKeys[$_][1])" Foreground="#9A95AD" FontSize="12"/>
      </StackPanel>
      <TextBlock x:Name="hwval_$_" Text="..." Foreground="#F4F1FA" FontSize="16" FontWeight="SemiBold" Margin="0,4,0,2" TextTrimming="CharacterEllipsis"/>
      <TextBlock x:Name="hwhint_$_" Text="" Style="{StaticResource CardDesc}"/>
    </StackPanel>
  </Grid>
</Border>
"@ }) -join ''

$toolCards = ($Tools | ForEach-Object {
@"
<Border Style="{StaticResource Card}">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Style="{StaticResource Bubble}"><TextBlock Text="&#x$($_.Icon);" Style="{StaticResource Icon}"/></Border>
    <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
      <TextBlock Text="$($_.Title)" Style="{StaticResource CardTitle}"/>
      <TextBlock Text="$($_.Desc)" Style="{StaticResource CardDesc}"/>
    </StackPanel>
    <Button x:Name="tool_$($_.Id)" Tag="$($_.Id)" Grid.Column="2" Content="$($_.Btn)" Margin="0" Padding="16,7" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@ }) -join ''

$featCards = ($Features | ForEach-Object { New-Card "f_$($_.Id)" $_.Icon $_.Title $_.Desc "feat_$($_.Id)" 'Switch' 'ACTIVADO' }) -join ''

function New-Nav($name, $icon, $text) {
    "<RadioButton x:Name=`"nav_$name`" Tag=`"$name`" GroupName=`"nav`" Style=`"{StaticResource Nav}`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#x$icon;`" Style=`"{StaticResource Icon}`" Width=`"22`" FontSize=`"16`"/><TextBlock Text=`"$text`" Margin=`"12,0,0,0`" VerticalAlignment=`"Center`"/></StackPanel></RadioButton>"
}
$navItems = (New-Nav 'Home' $I.Home 'Inicio') + (New-Nav 'Tweaks' $I.Tune 'Optimizar') + (New-Nav 'Prefs' $I.Toggle 'Preferencias') +
            (New-Nav 'Startup' $I.Rocket 'Arranque') + (New-Nav 'Apps' $I.Apps 'Programas') + (New-Nav 'Features' $I.Window 'Funciones') + (New-Nav 'Tools' $I.Repair 'Herramientas') +
            (New-Nav 'Hw' $I.Pc 'Mi equipo') + (New-Nav 'Log' $I.Log 'Actividad')

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$AppName" Width="1240" Height="820" MinWidth="980" MinHeight="640"
        WindowStartupLocation="CenterScreen" Background="#0B0A10" Foreground="#E9E6F2"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13">
  <Window.Resources>
    <Style x:Key="Icon" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="17"/>
      <Setter Property="Foreground" Value="#C084FC"/>
      <Setter Property="HorizontalAlignment" Value="Center"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="Bubble" TargetType="Border">
      <Setter Property="Width" Value="40"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="CornerRadius" Value="10"/>
      <Setter Property="Background" Value="#22183A"/>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#15131D"/>
      <Setter Property="BorderBrush" Value="#262236"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
      <Setter Property="Padding" Value="16,14"/>
      <Setter Property="Margin" Value="0,0,12,12"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
    <Style x:Key="CardTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#F4F1FA"/>
    </Style>
    <Style x:Key="CardDesc" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Foreground" Value="#9A95AD"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,3,0,0"/>
    </Style>
    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Foreground" Value="#8B84A3"/>
      <Setter Property="Margin" Value="2,8,0,10"/>
    </Style>
    <Style x:Key="PageTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="26"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#F4F1FA"/>
      <Setter Property="FontFamily" Value="Segoe UI Variable Display, Segoe UI"/>
    </Style>
    <Style x:Key="PageSub" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Foreground" Value="#9A95AD"/>
      <Setter Property="Margin" Value="0,4,0,18"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#B7B1C9"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="10,2"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Grid>
              <Border x:Name="bg" Background="Transparent" CornerRadius="8" Padding="12,10">
                <ContentPresenter/>
              </Border>
              <Border x:Name="bar" Width="3" Height="18" CornerRadius="2" Background="#A855F7" HorizontalAlignment="Left" Visibility="Collapsed"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bg" Property="Background" Value="#17141F"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="bg" Property="Background" Value="#1F1830"/>
                <Setter TargetName="bar" Property="Visibility" Value="Visible"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#E9E6F2"/>
      <Setter Property="Background" Value="#1B1826"/>
      <Setter Property="BorderBrush" Value="#2E2942"/>
      <Setter Property="Padding" Value="18,9"/>
      <Setter Property="Margin" Value="0,0,10,0"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="9" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#A855F7"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.8"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background">
        <Setter.Value>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#9333EA" Offset="0"/>
            <GradientStop Color="#C026D3" Offset="1"/>
          </LinearGradientBrush>
        </Setter.Value>
      </Setter>
      <Setter Property="BorderBrush" Value="#B15CF5"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="28,10"/>
    </Style>
    <Style x:Key="ProfileBtn" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,12,0"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="#15131D" BorderBrush="#262236" BorderThickness="1" CornerRadius="14" Padding="18">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#A855F7"/>
                <Setter TargetName="b" Property="Background" Value="#1A1526"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Round" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="c" Width="24" Height="24" CornerRadius="12" BorderThickness="2" BorderBrush="#4B4560" Background="Transparent">
              <Path x:Name="m" Data="M6,12 L10,16 L17.5,8" Stroke="White" StrokeThickness="2.2" Visibility="Collapsed" Margin="-2,-2,0,0"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="c" Property="BorderBrush" Value="#C084FC"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="c" Property="Background" Value="#A855F7"/>
                <Setter TargetName="c" Property="BorderBrush" Value="#A855F7"/>
                <Setter TargetName="m" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="t" Width="44" Height="22" CornerRadius="11" Background="#2A2638" BorderBrush="#3A3550" BorderThickness="1">
              <Ellipse x:Name="k" Width="14" Height="14" Fill="#8B84A3" HorizontalAlignment="Left" Margin="4,0,0,0"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="t" Property="Background" Value="#A855F7"/>
                <Setter TargetName="t" Property="BorderBrush" Value="#A855F7"/>
                <Setter TargetName="k" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="k" Property="Margin" Value="0,0,4,0"/>
                <Setter TargetName="k" Property="Fill" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="6"/>
      <Setter Property="MinWidth" Value="6"/>
      <Setter Property="Margin" Value="4,0,0,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb"><Border Background="#3A3550" CornerRadius="3"/></ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="230"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- ===== Menu lateral ===== -->
    <Border Grid.Column="0" Background="#0F0E15" BorderBrush="#1C1928" BorderThickness="0,0,1,0">
      <DockPanel>
        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="22,26,0,28">
          <Border Width="40" Height="40" CornerRadius="11">
            <Border.Background>
              <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                <GradientStop Color="#7C3AED" Offset="0"/>
                <GradientStop Color="#D946EF" Offset="1"/>
              </LinearGradientBrush>
            </Border.Background>
            <TextBlock Text="PK" Foreground="White" FontWeight="Black" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="$AppName" FontSize="18" FontWeight="Bold" Foreground="#F4F1FA" FontFamily="Segoe UI Variable Display, Segoe UI"/>
            <TextBlock Text="Windows, sin ponzo&#241;a" FontSize="11" Foreground="#8B84A3"/>
          </StackPanel>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom" Margin="24,0,0,20">
          <TextBlock Text="v$AppVersion  &#183;  github.com/Jperezr24" FontSize="11" Foreground="#5E5874"/>
        </StackPanel>
        <StackPanel>
          $navItems
        </StackPanel>
      </DockPanel>
    </Border>

    <!-- ===== Contenido ===== -->
    <Grid Grid.Column="1">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- Buscador -->
      <Border Grid.Row="0" Margin="32,22,32,0" HorizontalAlignment="Right" Width="320" Background="#15131D" BorderBrush="#262236" BorderThickness="1" CornerRadius="10">
        <Grid>
          <TextBlock Text="&#x$($I.Search);" Style="{StaticResource Icon}" FontSize="13" Foreground="#6E6787" HorizontalAlignment="Left" Margin="12,0,0,0"/>
          <TextBlock x:Name="searchHint" Text="Buscar ajuste o programa..." Foreground="#6E6787" VerticalAlignment="Center" Margin="36,0,0,0" IsHitTestVisible="False"/>
          <TextBox x:Name="txtSearch" Background="Transparent" Foreground="#E9E6F2" BorderThickness="0" CaretBrush="#C084FC" VerticalContentAlignment="Center" Padding="32,8,8,8"/>
        </Grid>
      </Border>

      <!-- ===== Paginas ===== -->
      <Grid Grid.Row="1" Margin="32,0,20,0">

        <!-- INICIO -->
        <ScrollViewer x:Name="page_Home" VerticalScrollBarVisibility="Auto">
          <StackPanel Margin="0,0,12,20">
            <Border x:Name="updBanner" Visibility="Collapsed" Background="#1F1830" BorderBrush="#7E3FD0" BorderThickness="1" CornerRadius="12" Padding="16,12" Margin="0,0,12,18">
              <DockPanel>
                <Button x:Name="btnUpdate" DockPanel.Dock="Right" Content="Ver en GitHub" Margin="0" Padding="16,7"/>
                <StackPanel VerticalAlignment="Center">
                  <TextBlock x:Name="updTitle" Text="" Foreground="#F4F1FA" FontWeight="SemiBold" FontSize="14"/>
                  <TextBlock Text="Con el comando irm siempre se usa la &#250;ltima versi&#243;n. Si usas el archivo descargado, b&#225;jalo de nuevo." Style="{StaticResource CardDesc}"/>
                </StackPanel>
              </DockPanel>
            </Border>
            <TextBlock Text="Hola &#x1F44B;" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Elige un perfil para empezar. Marca los ajustes adecuados y podr&#225;s revisarlos antes de aplicar." Style="{StaticResource PageSub}"/>
            <UniformGrid Columns="4" Margin="0,0,0,26">
              $profileCards
            </UniformGrid>
            <TextBlock Text="ESTADO DE TU PC" Style="{StaticResource Section}"/>
            <UniformGrid Columns="4">
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Ram" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Memoria RAM" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Ram" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Hz" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Monitor" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Hz" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Restore" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Restauraci&#243;n" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Restore" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Startup" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Arranque" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Startup" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
            </UniformGrid>
            <TextBlock x:Name="homeHint" Text="" Style="{StaticResource CardDesc}" Margin="2,4,0,0"/>
          </StackPanel>
        </ScrollViewer>

        <!-- OPTIMIZAR -->
        <Grid x:Name="page_Tweaks" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Optimizar" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Marca lo que quieras y pulsa Aplicar. Antes de cambiar nada ver&#225;s un resumen. Los que ya tienes salen como APLICADO." Style="{StaticResource PageSub}" Margin="0,4,0,6"/>
            <TextBlock x:Name="appliedSummary" Text="" Foreground="#34D399" FontSize="12" Margin="0,0,0,14"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,0,0,10">
              <TextBlock Text="ESENCIALES" Style="{StaticResource Section}"/>
              <UniformGrid Columns="2">$essCards</UniformGrid>
              <TextBlock Text="AVANZADOS  &#183;  CON CUIDADO" Style="{StaticResource Section}" Foreground="#F59E0B" Margin="2,14,0,10"/>
              <UniformGrid Columns="2">$advCards</UniformGrid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- PREFERENCIAS -->
        <Grid x:Name="page_Prefs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Preferencias" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Muestran c&#243;mo est&#225; tu Windows ahora mismo y se aplican al instante al pulsarlas." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$prefCards</UniformGrid>
              <TextBlock Text="PARA PROGRAMAR" Style="{StaticResource Section}" Margin="2,14,0,10"/>
              <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$devCards</UniformGrid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- ARRANQUE -->
        <Grid x:Name="page_Startup" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Arranque" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Programas que se abren solos al encender el PC. Apagarlos no los desinstala: solo dejan de arrancar solos. Se aplica al momento." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid x:Name="startupGrid" Columns="2" VerticalAlignment="Top" Margin="0,0,0,10"/>
          </ScrollViewer>
        </Grid>

        <!-- FUNCIONES DE WINDOWS -->
        <Grid x:Name="page_Features" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Funciones de Windows" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Componentes opcionales que trae Windows. Activar o desactivar uno necesita reiniciar el PC." Style="{StaticResource PageSub}" Margin="0,4,0,6"/>
            <TextBlock x:Name="featSummary" Text="Comprobando el estado..." Foreground="#34D399" FontSize="12" Margin="0,0,0,14"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$featCards</UniformGrid>
          </ScrollViewer>
        </Grid>

        <!-- HERRAMIENTAS -->
        <Grid x:Name="page_Tools" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Herramientas" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Acciones de un clic para arreglar y mantener Windows." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$toolCards</UniformGrid>
          </ScrollViewer>
        </Grid>

        <!-- PROGRAMAS -->
        <Grid x:Name="page_Apps" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Programas" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Se instalan con winget, el instalador oficial de Microsoft, desde la fuente oficial de cada programa. Sin publicidad ni extras." Style="{StaticResource PageSub}" Margin="0,4,0,6"/>
            <TextBlock x:Name="appsSummary" Text="Comprobando qu&#233; programas tienes instalados..." Foreground="#34D399" FontSize="12" Margin="0,0,0,14"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,0,0,10">$appSections</StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- MI EQUIPO -->
        <Grid x:Name="page_Hw" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Mi equipo" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Diagn&#243;stico r&#225;pido. Verde: bien. Naranja: se puede mejorar a mano. Esta p&#225;gina no cambia nada." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$hwCards</UniformGrid>
          </ScrollViewer>
        </Grid>

        <!-- ACTIVIDAD -->
        <Grid x:Name="page_Log" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Actividad" Style="{StaticResource PageTitle}"/>
            <TextBlock x:Name="logPath" Text="" Style="{StaticResource PageSub}"/>
          </StackPanel>
          <Border Grid.Row="1" Background="#0F0E15" BorderBrush="#262236" BorderThickness="1" CornerRadius="12" Padding="12" Margin="0,0,12,12">
            <TextBox x:Name="txtLog" IsReadOnly="True" Background="Transparent" Foreground="#D8B4FE" BorderThickness="0"
                     FontFamily="Cascadia Mono, Consolas" FontSize="12" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap"/>
          </Border>
        </Grid>
      </Grid>

      <!-- ===== Barra inferior ===== -->
      <Border Grid.Row="2" Background="#0F0E15" BorderBrush="#1C1928" BorderThickness="0,1,0,0" Padding="32,14">
        <DockPanel LastChildFill="True">
          <StackPanel x:Name="bar_Tweaks" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnSelRec" Content="Recomendado"/>
            <Button x:Name="btnSelNone" Content="Ninguno"/>
            <Button x:Name="btnUndo" Content="Deshacer marcados"/>
            <Button x:Name="btnApply" Content="Aplicar" Style="{StaticResource Primary}" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Prefs" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnExplorer" Content="Reiniciar Explorador" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Apps" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnUpgrade" Content="Actualizar todo"/>
            <Button x:Name="btnInstall" Content="Instalar marcados" Style="{StaticResource Primary}" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Startup" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnTaskMgr" Content="Abrir Administrador de tareas"/>
            <Button x:Name="btnStartupRefresh" Content="Actualizar lista" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Hw" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnHwRefresh" Content="Volver a revisar" Margin="0"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <Ellipse Width="7" Height="7" Fill="#A855F7" Margin="0,0,10,0"/>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="txtStatus" Text="Listo" Foreground="#8B84A3" FontSize="12" TextTrimming="CharacterEllipsis" MaxWidth="520"/>
              <Grid x:Name="progBox" Visibility="Collapsed" Margin="0,6,0,0" Width="300" HorizontalAlignment="Left">
                <Border Height="4" CornerRadius="2" Background="#262236"/>
                <Border x:Name="progFill" Height="4" CornerRadius="2" HorizontalAlignment="Left" Width="0">
                  <Border.Background>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                      <GradientStop Color="#9333EA" Offset="0"/>
                      <GradientStop Color="#D946EF" Offset="1"/>
                    </LinearGradientBrush>
                  </Border.Background>
                </Border>
              </Grid>
            </StackPanel>
          </StackPanel>
        </DockPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$sync.Window = [Windows.Markup.XamlReader]::Load($reader)
$W = $sync.Window
$sync.Log    = $W.FindName('txtLog')
$sync.Status = $W.FindName('txtStatus')
$W.FindName('logPath').Text = "Todo lo que hace $AppName queda guardado en: $logFile"
