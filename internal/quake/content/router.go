package content

import (
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"

	"github.com/labstack/echo/v4"
	"github.com/labstack/echo/v4/middleware"
)

type Config struct {
	AssetsDir string
}

func NewRouter(cfg *Config) (*echo.Echo, error) {
	e := echo.New()
	e.Use(middleware.Logger())
	e.Use(middleware.Recover())
	e.Use(middleware.CORSWithConfig(middleware.CORSConfig{
		AllowOrigins: []string{"*"},
		AllowHeaders: []string{echo.HeaderOrigin, echo.HeaderContentType, echo.HeaderAccept},
	}))
	// The production content volume is mounted read-only. Recompute the catalog
	// when the content process restarts after an administrator updates the maps.
	assets := sync.OnceValues(func() ([]*File, error) { return getAssets(cfg.AssetsDir) })
	e.GET("/", func(c echo.Context) error { return c.Redirect(http.StatusTemporaryRedirect, "/maps") })
	e.GET("/assets/manifest.json", func(c echo.Context) error {
		files, err := assets()
		if err != nil {
			return err
		}
		return c.JSONPretty(http.StatusOK, files, "   ")
	})
	e.Match([]string{http.MethodGet, http.MethodHead}, "/assets/*", func(c echo.Context) error {
		raw := c.Param("*")
		if !fs.ValidPath(raw) {
			return echo.ErrNotFound
		}
		name := trimAssetName(raw)
		if !fs.ValidPath(name) || !hasExts(name, ".pk3", ".sh", ".run") {
			return echo.ErrNotFound
		}
		f, err := os.OpenInRoot(cfg.AssetsDir, name)
		if err != nil {
			return echo.ErrNotFound
		}
		defer f.Close()
		info, err := f.Stat()
		if err != nil || !info.Mode().IsRegular() {
			return echo.ErrNotFound
		}
		http.ServeContent(c.Response(), c.Request(), info.Name(), info.ModTime(), f)
		return nil
	})
	e.GET("/maps", func(c echo.Context) error {
		maps, err := getMaps(cfg.AssetsDir)
		if err != nil {
			return err
		}
		return c.JSONPretty(http.StatusOK, maps, "   ")
	})
	return e, nil
}

func trimAssetName(s string) string {
	d, f := filepath.Split(s)
	f = f[strings.Index(f, "-")+1:]
	return filepath.Join(d, f)
}
