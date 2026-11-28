# WinOptimizer Pro

Aplicativo desktop para Windows com interface WPF, escrito em PowerShell. Reúne ferramentas de limpeza, diagnóstico e gerenciamento do sistema.

## Requisitos

- Windows 10 ou 11
- Windows PowerShell 5.1

## Como iniciar

1. Baixe ou clone este repositório.
2. Execute `Iniciar Otimizador.bat` para abrir o aplicativo.
3. Para recursos que exigem privilégios elevados, execute `Iniciar Otimizador (Administrador).bat`.

Os arquivos `MainWindow.xaml` e `LogWindow.xaml` devem permanecer junto de `Optimizer.ps1`.

## Arquivos principais

- `Optimizer.ps1`: lógica do aplicativo.
- `MainWindow.xaml`: janela principal.
- `LogWindow.xaml`: janela de histórico.
- `Iniciar Otimizador.bat` e `Iniciar Otimizador (Administrador).bat`: inicializadores.
- `Iniciar Otimizador.vbs`: inicializador sem janela de console.
- `Criar Atalho na Area de Trabalho.ps1`: cria um atalho na área de trabalho do usuário atual.
